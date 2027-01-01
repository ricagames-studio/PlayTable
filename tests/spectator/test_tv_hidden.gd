extends SceneTree

## Projeções públicas das mesas com segredo e a fila com atraso.
##
## Godot --headless --path . --script tests/spectator/test_tv_hidden.gd
##
## Tudo entra por `load()`: este script compila antes dos autoloads.

const PEOPLE := ["Ana", "Bia", "Caio", "Duda"]

var hidden: GDScript
var format: GDScript
var checks := 0
var failures := 0
var now := 0


## Uma cena de motor vista por uma cadeira qualquer, sem abrir sala.
class Reader extends Node:
	var game_id := ""
	var game_over := false
	var state := {}
	var seat := 0
	var _online := false
	var _playing := true

	func net_seat() -> int:
		return seat


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Um erro no meio de um caso não pode deixar o processo aberto.
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("TV_HIDDEN tempo esgotado")
		quit(2))
	root.get_node("SceneManager").process_mode = Node.PROCESS_MODE_DISABLED
	root.get_node("GameEventBus").set_block_signals(true)
	hidden = load("res://core/spectator/TVHidden.gd")
	format = load("res://core/spectator/TVBoardView.gd")
	for test: Callable in [_unknown, _domino, _domino_net, _naval, _memory, _uno, _poker,
			_truco_seats, _truco_secrets, _bluff, _stop, _social_scenes,
			_delay, _late_and_future, _revocation, _retention, _overflow]:
		var before := failures
		# O caso que morre num erro de script devolve nulo.
		var done: Variant = await test.call()
		check(done == true, "%s chegou ao fim" % test.get_method())
		print("%s %s" % ["ok  " if failures == before else "FAIL", test.get_method()])
	print("TV_HIDDEN %d verificações, %d falhas" % [checks, failures])
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("  falhou: ", what)


func same(got: Variant, wanted: Variant, what: String) -> void:
	check(got == wanted, "%s: veio %s, esperado %s" % [what, got, wanted])


## A vista da mesa, que tem de existir e obedecer ao contrato.
func see(table: Node) -> Dictionary:
	var view: Dictionary = hidden.project(table.game_id, table)
	if not view.is_empty() and OS.get_environment("TVTEST_EXPORT") == "1":
		var public_view := view
		if table.game_id == "poker":
			public_view = load("res://core/spectator/TVNetworkView.gd").project("poker", table)
			check(format.is_valid(public_view) and public_view.scores.all(func(n): return n == 0),
					"só a vista sem fichas pode ir para a TV")
		print("VIEW ", JSON.stringify({"v": 1, "game": "playtable/" + str(table.game_id),
			"generation": 1, "seq": 1, "view": public_view}))
	check(format.is_valid(view), "%s: vista válida, veio %s" % [table.game_id, view])
	return view


func open(path: String) -> Node:
	var scene: Node = load(path).instantiate()
	root.add_child(scene)
	for i in 5:
		await process_frame
	return scene


# ------------------------------------------------------------- cenas do Godot

func _unknown() -> bool:
	var table := Reader.new()
	table.game_id = "fodinha"
	same(hidden.project("fodinha", table), {}, "jogo fora da lista")
	same(hidden.project("stop", table), {}, "cena de outro jogo")
	same(hidden.project("stop", null), {}, "sem cena")
	table.game_id = "domino"
	same(hidden.project("domino", table), {}, "cena sem os campos")
	table.free()
	return true


func _domino() -> bool:
	var scene: Node = await open("res://games/domino/DominoGame.tscn")
	var before := see(scene)
	var opening: Dictionary = scene.board_chain[0]
	same(before.cells.slice(0, 3), [opening.a, opening.b, -1], "só a abertura na mesa")
	same(before.scores, [scene.player_hand.size(), scene.ai_hand.size()], "pedras nas mãos")
	for hand: Array in [scene.player_hand, scene.ai_hand]:
		for i in hand.size():
			var tile: Dictionary = hand[i]
			hand[i] = scene.boneyard[i]
			scene.boneyard[i] = tile
	same(see(scene), before, "outras mãos e outro monte")
	scene.assentar_pedra({"a": scene.right_end, "b": 3}, "right")
	same(see(scene).cells.slice(0, 5), [opening.a, opening.b, opening.b, 3, -1], "pedra jogada")
	scene.free()
	return true


func _domino_net() -> bool:
	var scene: Node = await open("res://games/domino/DominoGame.tscn")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	scene.mesa = load("res://games/domino/DominoTable.gd").new(4, rng)
	scene.board_chain = scene.mesa.chain
	scene.em_rede = true
	var before := see(scene)
	same(before.scores.size(), 4, "quatro cadeiras")
	same(before.turn, scene.mesa.turn + 1, "vez pela cadeira da sala")
	# Quem publica não muda a vista: nada depende da mão deste aparelho.
	scene.player_hand = scene.mesa.hands[2]
	scene.is_player_turn = not scene.is_player_turn
	same(see(scene), before, "mesma vista de outro aparelho")
	scene.free()
	return true


func _naval() -> bool:
	var rules: GDScript = load("res://games/batalha_naval/BattleshipRules.gd")
	var scene: Node = await open("res://games/batalha_naval/BattleshipGame.tscn")
	var empty := see(scene)
	same(empty.cells.count(0), 100, "nada durante o posicionamento")
	same(empty.turn, 0, "sem vez no posicionamento")
	scene._on_btn_random_pressed()
	same(see(scene), empty, "frota posta não aparece")

	scene.fase = 1
	var top := range(5).map(func(r: int) -> Array: return [Vector2i(r, 0), false])
	var low := range(5).map(func(r: int) -> Array: return [Vector2i(r + 5, 0), false])
	var views := []
	for fleet: Array in [top, low]:
		scene.ai_ships = rules.fleet_from_wire(fleet, scene.ai_grid)
		rules.register_shot(scene.ai_grid, Vector2i(0, 9), scene.ai_ships)
		views.append(see(scene))
	same(views[0], views[1], "frotas diferentes, mesmo tiro na água")
	same(views[0].cells[9], 4, "água na frota do lado 2")

	scene.ai_ships = rules.fleet_from_wire(top, scene.ai_grid)
	rules.register_shot(scene.ai_grid, Vector2i(4, 0), scene.ai_ships)
	same(see(scene).cells[40], 8, "acerto")
	same(see(scene).cells[41], 0, "resto do navio atingido segue oculto")
	rules.register_shot(scene.ai_grid, Vector2i(4, 1), scene.ai_ships)
	same(see(scene).cells.slice(40, 43), [12, 12, 0], "navio afundado")
	same(see(scene).scores, [1, 0], "navio afundado no placar")
	scene.game_over = true
	same(see(scene).cells.count(0), 98, "o fim não abre a frota")
	scene.free()
	return true


func _memory() -> bool:
	var scene: Node = await open("res://games/memoria/MemoryGame.tscn")
	var closed := see(scene)
	same(closed.cells.count(0), scene.cards.size(), "todas fechadas")
	var last: Control = scene.cards.back()
	var symbols: Array = scene.cards.map(func(card: Control) -> int: return card.symbol_type)
	symbols.reverse()
	for i in symbols.size():
		scene.cards[i].symbol_type = symbols[i]
	same(see(scene), closed, "outro baralho")

	var first: Control = scene.cards[0]
	first.is_face_up = true
	same(see(scene).cells[0], first.symbol_type + 1, "carta aberta")
	first.is_face_up = false
	same(see(scene), closed, "carta fechada de novo")

	# A cena soma o par no toque, antes de a segunda carta abrir.
	first.is_face_up = true
	last.symbol_type = first.symbol_type
	scene.pairs_found = 1
	same(see(scene).scores, [0], "o placar não entrega o par")
	last.is_face_up = true
	first.is_matched = true
	last.is_matched = true
	same(see(scene).scores, [1], "par na mesa")
	same(see(scene).cells[0], -1 - first.symbol_type, "par feito")
	scene.free()
	return true


func _uno() -> bool:
	var card: GDScript = load("res://shared/core_engine/cards/Card.gd")
	var scene: Node = await open("res://games/unolike/UnoLikeGame.tscn")
	var before := see(scene)
	same(before.scores, [7, 7], "cartas nas mãos")
	var hand: RefCounted = scene.player_hand
	scene.player_hand = scene.ai_hand
	scene.ai_hand = hand
	scene.draw_pile.cards.reverse()
	same(see(scene), before, "outras mãos e outro monte")
	scene.discard_pile.push(card.new(7, 0, card.ColorType.BLUE, "number"))
	scene.active_color = card.ColorType.BLUE
	same(see(scene).cells, [21, 2], "sete azul")
	scene.discard_pile.push(card.new(54, 0, card.ColorType.WILD, "wild4"))
	scene.waiting_color_pick = true
	same(see(scene).cells, [54, 0], "curinga à espera da cor")

	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	scene.mesa = load("res://games/unolike/UnoTable.gd").new(3, rng)
	scene.discard_pile = scene.mesa.discard_pile
	scene.em_rede = true
	var thinking := see(scene)
	scene.waiting_color_pick = false
	same(see(scene), thinking, "em rede ninguém sabe que há um curinga na mão")
	same(thinking.scores, [7, 7, 7], "três cadeiras")
	scene.free()
	return true


func _poker() -> bool:
	var scene: Node = await open("res://games/poker/PokerGame.tscn")
	var game: RefCounted = scene.holdem.game
	var felt: Control = scene.holdem.felt
	same(see(scene).cells.count(0), 15, "mesa vazia")
	check(game.start_hand(), "mão distribuída")
	felt.visible_hands = [2, 2, 2, 2, 2]
	felt.visible_board = 0
	var before := see(scene)
	same(before.cells, [0, 0, 0, 0, 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1], "mãos fechadas")
	var hand: Array = game.seats[0].hand
	game.seats[0].hand = game.seats[3].hand
	game.seats[3].hand = hand
	game.deck.cards.reverse()
	same(see(scene), before, "outras mãos e outro monte")

	game.board.append_array(game.deck.draw_many(3))
	same(see(scene), before, "a rua espera a crupiê")
	felt.visible_board = 3
	same(see(scene).cells.slice(0, 5).count(0), 2, "flop aberto")

	game.seats[1].folded = true
	game.finished = true
	game.actor = -1
	same(see(scene).cells.slice(5).count(-1), 8, "fim sem confronto não mostra")
	game.showdown = true
	var shown := see(scene)
	same([shown.cells[6], shown.cells[11]], [0, 0], "quem desistiu nunca mostra")
	same(shown.cells.count(-1), 0, "confronto aberto")
	scene.free()
	return true


# ------------------------------------------------------------ cenas do motor

func engine(id: String, seed_value: int, people: Array) -> RefCounted:
	var native: RefCounted = ClassDB.instantiate("SocialMatch")
	native.start_table(id, seed_value, 1, PackedStringArray(people))
	return native


## A vista pública feita a partir de cada cadeira. Cada uma conhece segredos
## diferentes, então todas iguais é a prova de que nenhum entrou.
func from_all(id: String, native: RefCounted, seats: int) -> Dictionary:
	var table := Reader.new()
	table.game_id = id
	var first := {}
	for seat in range(1, seats + 1):
		table.seat = seat
		table.state = JSON.parse_string(native.view_from(seat))
		var view := see(table)
		if seat == 1:
			first = view
		same(view, first, "%s pela cadeira %d" % [id, seat])
	table.free()
	return first


func _truco_seats() -> bool:
	for id: String in ["truco_paulista", "truco_mineiro"]:
		var native := engine(id, 11, PEOPLE)
		var view := from_all(id, native, 4)
		same(view.cells[0] > 0, id == "truco_paulista", "vira")
		same(view.turn, 1, "a cadeira 1 abre")
		check(native.act(1, "play/0"), "primeira carta")
		view = from_all(id, native, 4)
		check(view.cells[1] > 0 and view.cells.slice(2) == [0, 0, 0], "carta na cadeira 1")
		check(native.act(2, "raise"), "pedido")
		view = from_all(id, native, 4)
		check(view.turn == 0 and view.cells[1] > 0, "pedido na mesa")
		check(native.act(3, "accept"), "aceite")
		for seat in [2, 3, 4]:
			check(native.act(seat, "play/0"), "carta da cadeira %d" % seat)
		view = from_all(id, native, 4)
		same(view.cells.slice(1).count(0), 0, "vaza completa")
	# Correr dá um ponto à outra dupla, e o placar não gira com quem lê.
	var folded := engine("truco_paulista", 11, PEOPLE)
	folded.act(1, "raise")
	folded.act(2, "fold")
	same(from_all("truco_paulista", folded, 4).scores, [1, 0], "ponto da dupla 1 e 3")
	return true


func _truco_secrets() -> bool:
	# Sem vira, duas distribuições só diferem no que ninguém pode ver.
	var one := engine("truco_mineiro", 1, PEOPLE)
	var two := engine("truco_mineiro", 2, PEOPLE)
	check(one.view_from(1) != two.view_from(1), "mãos diferentes")
	same(from_all("truco_mineiro", one, 4), from_all("truco_mineiro", two, 4), "sementes diferentes")

	var other := engine("truco_paulista", 11, ["7♥", "Nós 9 × 9 Elas", "Vira A♠", "Zé"])
	same(from_all("truco_paulista", other, 4),
		from_all("truco_paulista", engine("truco_paulista", 11, PEOPLE), 4), "nomes diferentes")

	var table := Reader.new()
	table.game_id = "truco_paulista"
	table.state = JSON.parse_string(engine("truco_paulista", 11, PEOPLE).view_from(1))
	var before := see(table)
	table.state.hand = [{"face": "4♣"}, {"face": "7♥"}]
	table.state.message = "Confira a mão de Caio. Jogar vale 3."
	table.state.rows.append({"title": "Caio · seu parceiro", "cards": [{"face": "3♠"}]})
	same(see(table), before, "mão e parceiro ficam de fora")

	table.state.turn = null
	table.state.names = ["Você", "Ana", "Bia", "Ana"]
	table.state.rows[1] = {"title": "Ana", "cards": [{"face": "3♠"}]}
	same(hidden.project("truco_paulista", table), {}, "nomes iguais deixam dúvida")
	table.game_over = true
	same(hidden.project("truco_paulista", table), {}, "sala que caiu")
	table.free()
	return true


func _bluff() -> bool:
	var people := PEOPLE.slice(0, 3)
	var games := [engine("dados_blefe", 1, people), engine("dados_blefe", 2, people)]
	check(games[0].view_from(1) != games[1].view_from(1), "dados diferentes")
	var closed := from_all("dados_blefe", games[0], 3)
	same(from_all("dados_blefe", games[1], 3), closed, "copos fechados")
	same(closed.cells.count(-1), 15, "quinze dados cobertos")
	for native: RefCounted in games:
		check(native.act(1, "bid/2/3"), "declaração")
	var claimed := from_all("dados_blefe", games[0], 3)
	same(from_all("dados_blefe", games[1], 3), claimed, "declaração igual, dados diferentes")
	same(claimed.cells.slice(0, 5), [2, 3, 1, 0, 0], "dois três da cadeira 1")
	same(claimed.turn, 2, "vez da cadeira 2")
	check(games[0].act(2, "doubt"), "desafio")
	var shown := from_all("dados_blefe", games[0], 3)
	same(shown.cells.slice(5).filter(func(v: int) -> bool: return v < 1 or v > 6), [], "copos abertos")

	var table := Reader.new()
	table.game_id = "dados_blefe"
	table.state = JSON.parse_string(games[0].view_from(1))
	table._online = true
	same(hidden.project("dados_blefe", table), {}, "mesa do servidor próprio")
	table._online = false
	table._playing = false
	same(hidden.project("dados_blefe", table), {}, "tela de escolha")
	table.free()
	return true


func _stop() -> bool:
	var people := PEOPLE.slice(0, 2)
	var games := [engine("stop", 5, people), engine("stop", 5, people)]
	var before := from_all("stop", games[0], 2)
	same([before.family, before.cells, before.scores], ["score", [1], [0, 0]], "só placar")
	var letter: String = JSON.parse_string(games[0].view_from(1)).letter
	for i in 2:
		var words := range(4).map(func(n: int) -> String: return letter + ["segredo", "outro"][i] + "abcd"[n])
		check(games[i].act(1, "send/" + JSON.stringify(words)), "respostas")
		same(from_all("stop", games[i], 2), before, "resposta entregue não aparece")
		check(games[i].act(2, 'send/["","","",""]'), "folha em branco")
		same(from_all("stop", games[i], 2), before, "correção não aparece")
		for category in 4:
			check(games[i].act(1, "confirm"), "categoria conferida")
	var closed := from_all("stop", games[0], 2)
	same(closed.scores, [40, 0], "total da rodada")
	same(from_all("stop", games[1], 2), closed, "outras palavras, mesmos pontos")
	return true


## As cenas de verdade têm os campos que as projeções leem.
func _social_scenes() -> bool:
	for id: String in ["truco_paulista", "truco_mineiro", "dados_blefe", "stop"]:
		var scene: Node = await open("res://games/%s/Game.tscn" % id)
		if id == "dados_blefe":
			same(hidden.project(id, scene), {}, "blefe antes de sentar")
			scene._practice()
		elif id == "stop":
			same(hidden.project(id, scene), {}, "stop antes de começar")
			check(scene.play("start/3"), "três pessoas")
		see(scene)
		scene.free()
	return true


# ----------------------------------------------------------------------- fila

func line(delay := 1000, retention := 5000) -> RefCounted:
	now = 0
	return hidden.Timeline.new(func() -> int: return now, delay, retention)


func score(points: int) -> Dictionary:
	return format.make("score", 1, 1, [1], 0, [points], false)


func _delay() -> bool:
	var tv := line()
	var view := score(1)
	check(tv.publish(view), "aceita a vista")
	view.scores[0] = 99
	now = 999
	same(tv.latest(), {}, "um milésimo antes")
	now = 1000
	same(tv.latest(), {"seq": 1, "view": score(1)}, "na hora, com a cópia do envio")
	var read: Dictionary = tv.latest()
	read.view.scores[0] = 77
	same(tv.latest().view, score(1), "quem lê não altera a fila")
	now = 0
	check(tv.publish(score(2)), "relógio que volta")
	now = 1999
	same(tv.latest().seq, 1, "o atraso conta do maior instante visto")
	now = 2000
	same(tv.latest().seq, 2, "segunda liberada")
	var extra := score(3)
	extra["hand"] = [1]
	check(not tv.publish(extra) and not tv.publish({}), "recusa campo a mais e vista vazia")
	for bad: int in [0, -5]:
		check(not line(bad).publish(score(1)), "sem atraso não há fila")
	return true


func _late_and_future() -> bool:
	var tv := line()
	for i in 4:
		now = i * 500
		tv.publish(score(i))
	# Em 1500 as de 0 e 500 já saíram; as de 1000 e 1500 seguem presas.
	same(tv.latest().seq, 2, "entrada tardia recebe a última liberada")
	same(tv.since(0).map(func(e: Dictionary) -> int: return e.seq), [1, 2], "retomada do começo")
	same(tv.since(2), [], "em dia")
	same(tv.since(3), [], "sequência que existe e está presa")
	same(tv.since(900), [], "sequência que não existe")
	now = 2000
	same(tv.since(2).map(func(e: Dictionary) -> int: return e.seq), [3], "liberada na hora dela")
	return true


func _revocation() -> bool:
	var tv := line()
	tv.publish(score(1))
	now = 1000
	tv.publish(score(2))
	check(not tv.latest().is_empty(), "no ar")
	tv.revoke()
	check(tv.is_revoked(), "revogada")
	same(tv.latest(), {}, "nada depois da revogação")
	same(tv.since(0), [], "nem na retomada")
	now = 60_000
	same(tv.latest(), {}, "a presa nunca sai")
	check(not tv.publish(score(3)), "nem aceita vista nova")
	return true


func _retention() -> bool:
	var tv := line(1000, 2000)
	tv.publish(score(1))
	now = 1000
	tv.publish(score(2))
	now = 3000
	same(tv.since(0).size(), 2, "dentro da retenção")
	now = 3001
	same(tv.since(0).map(func(e: Dictionary) -> int: return e.seq), [2], "a antiga sai")
	now = 900_000
	same(tv.latest().seq, 2, "mesa parada continua visível")
	tv.publish(score(2))
	now = 990_000
	same(tv.latest().seq, 2, "vista repetida não vira sequência")
	return true


func _overflow() -> bool:
	var limit: int = hidden.Timeline.MAX_ITEMS
	var tv := line(1000, 900_000)
	for i in limit * 2:
		tv.publish(score(i))
	now = 999
	tv.publish(score(-1))
	same(tv.since(0), [], "fila cheia não adianta nada")
	now = 1000
	same(tv.since(0).size(), limit - 1, "limite de itens")
	same(tv.latest().view, score(limit - 2), "a que entrou por último espera")
	now = 1999
	same(tv.latest().view, score(-1), "e sai no atraso dela")
	# Com itens já liberados, sai o mais antigo e o novo entra preso.
	tv.publish(score(-2))
	same(tv.since(0).size(), limit - 1, "o mais antigo deu lugar")
	same(tv.latest().view, score(-1), "a nova continua presa")
	return true
