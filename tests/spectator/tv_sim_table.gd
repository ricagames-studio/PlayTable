extends "res://tests/spectator/solo_tv_base.gd"

## As sete mesas de simulação na TV: o que aparece antes, durante e depois de
## cada revelação, com as cenas de verdade.
##
##   godot --headless --path . -s tests/spectator/tv_sim_table.gd
##
## Com TV_FIXTURES=<arquivo>, acrescenta ao arquivo uma linha JSON por vista
## diferente: {"game":"playtable/<id>","view":{...}}.
##
## Nenhuma rodada é jogada e nada abre rede: os resultados são inventados aqui e
## entregues só à apresentação. O acesso às mesas é simulado na memória do
## `WalletService`, com a carteira num perfil descartável.

const DEAL_A := {
	"left": [{"rank": 1, "suit": "H"}, {"rank": 2, "suit": "D"}, {"rank": 13, "suit": "S"}],
	"right": [{"rank": 10, "suit": "C"}, {"rank": 7, "suit": "S"}],
	"left_score": 3, "right_score": 7, "winner": "banker"}
const DEAL_B := {
	"left": [{"rank": 9, "suit": "C"}, {"rank": 12, "suit": "H"}],
	"right": [{"rank": 4, "suit": "D"}, {"rank": 4, "suit": "S"}],
	"left_score": 9, "right_score": 8, "winner": "player"}

var sim
var _folder := "user://test_tv_sim_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var _ledger_before := ""
var _fixtures: Array[String] = []


func cases() -> Array[Callable]:
	sim = load("res://core/spectator/TVSimTable.gd")
	return [_refusals, _roulette, _keno, _baccarat, _dragon_tiger, _slots, _fortune, _video_poker,
		_ledger, _export]


# ----------------------------------------------------------------- isolamento

## Antes do `_ready()` dos autoloads: é a única hora de desviar o save, que
## também decide a pasta da carteira.
func _initialize() -> void:
	var save := root.get_node_or_null("SaveManager")
	if save == null or save.is_node_ready():
		printerr("SOLO_TV recusado: o save já foi aberto, não há como isolar o perfil")
		for child in root.get_children():
			child.free()
		quit(2)
		return
	for variable: String in ["PLAYTABLE_TOKEN", "PLAYTABLE_DEVICE_KEY", "PLAYTABLE_CASINO_URL"]:
		OS.unset_environment(variable)
	# PlayerProfile leu o ambiente ao ser instanciado, antes deste _initialize.
	# Aqui só há o diário descartável. Não inicie sincronização no _ready.
	if OS.has_feature("editor"):
		root.get_node("PlayerProfile").server_owned = false
	OS.set_environment("PLAYTABLE_FRIENDS", "0")
	OS.set_environment("PLAYTABLE_API", "http://127.0.0.1:1/api/v2")
	OS.set_environment("PLAYTABLE_TV_BASE", "http://127.0.0.1:1")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_folder))
	save.save_path = _folder + "/save.json"
	super._initialize()


func _run() -> void:
	await process_frame
	var wallet := root.get_node("WalletService")
	if not wallet.use_profile(_folder + "/wallet") or wallet.network != null:
		printerr("SOLO_TV carteira de teste indisponível")
		_erase(_folder)
		quit(2)
		return
	_ledger_before = wallet._backend.snapshot()
	# Sem isto as mesas voltam ao menu no `_ready()`. Nada disto vai ao disco.
	wallet._status.merge({"unlocked_at": 1, "notice_version": wallet._config.notice,
		"balance": 100}, true)
	await super._run()
	_erase(_folder)


func _erase(folder: String) -> void:
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	for inner in DirAccess.get_directories_at(folder):
		_erase(folder.path_join(inner))
	DirAccess.remove_absolute(folder)


# --------------------------------------------------------------------- apoio

## As casas da vista, depois de conferir o contrato inteiro.
func cells(id: String, table: Node, phase: int) -> Array:
	var view: Dictionary = sim.project(id, table, phase)
	check(format.is_valid(view), "%s: vista válida, veio %s" % [id, view])
	if view.is_empty():
		return []
	same([view.turn, view.scores, view.finished], [0, [phase], false], id + ": campos fixos")
	var copy := view.duplicate(true)
	view.cells.fill(99)
	view.scores.fill(99)
	same(sim.project(id, table, phase), copy, id + ": a leitura não muda a mesa")
	var line := JSON.stringify({"game": "playtable/" + id, "view": copy})
	if line not in _fixtures:
		_fixtures.append(line)
	return copy.cells


func code(card: Dictionary) -> int:
	return "HDCS".find(card.suit) * 13 + card.rank


func steps(angle: float) -> int:
	return posmod(roundi(fposmod(angle, TAU) / TAU * 120.0), 120)


# --------------------------------------------------------------------- casos

func _refusals() -> bool:
	var bare := Bare.new()
	for id: String in sim.NEEDS:
		same(sim.project(id, bare, 0), {}, id + ": cena sem os campos")
		same(sim.project(id, null, 0), {}, id + ": sem cena")
	bare.free()
	var scene: Node = await open("res://games/dragon_tiger/DragonTigerGame.tscn")
	scene.set_process(false)
	for phase: int in [-1, 3]:
		same(sim.project("dragon_tiger", scene, phase), {}, "fase %d" % phase)
	for id: String in ["baccarat", "keno", "roleta_americana", "domino", ""]:
		same(sim.project(id, scene, 0), {}, "cena trocada: " + id)
	scene.free()
	return true


func _roulette() -> bool:
	var id := "roleta_americana"
	var scene: Node = await open("res://games/roleta_americana/RouletteGame.tscn")
	# O relógio da mesa não pode sortear durante o teste.
	scene.set_process(false)
	var wheel: Control = scene.wheel
	wheel.render_time(0, "", true)
	same(cells(id, scene, 0), [0, -1, -1], "espera: sem bola e sem casa")
	wheel.render_time(3000, "", true)
	same(cells(id, scene, 0), [60, -1, -1], "meia volta da roda")
	wheel.render_time(12000, "", true)
	var flying := cells(id, scene, 1)
	same(flying, [0, steps(wheel._ball), -1], "a bola corre na pista")

	wheel.render_time(16000, "17", true)
	var early := cells(id, scene, 1)
	wheel.render_time(16000, "00", true)
	same(cells(id, scene, 1), early, "com as apostas abertas a casa não muda o desenho")
	wheel.render_time(18500, "00", true)
	var closed := cells(id, scene, 1)
	same(closed[2], -1, "a casa espera o pouso")
	scene._pocket = "17"
	scene._receipt = {"pocket": "17", "stake": 5, "payout": 180}
	scene.bets = {"red": 7}
	scene.total = 7
	same(cells(id, scene, 1), closed, "casa da mesa, recibo e fichas não contam")
	scene._pocket = ""
	scene._receipt = {}
	scene.bets = {}
	scene.total = 0
	wheel.render_time(19999, "00", true)
	same(cells(id, scene, 1)[2], -1, "um instante antes do pouso")

	for row: Array in [["00", 37], ["0", 0], ["36", 36]]:
		wheel.render_time(20000, row[0], true)
		var ball: float = TAU * 20000 / 6000.0 + wheel.ORDER.find(row[0]) * TAU / 38.0
		same(cells(id, scene, 2), [40, steps(ball), row[1]], "pouso em " + row[0])
	wheel._pocket = "38"
	same(sim.project(id, scene, 2), {}, "casa que não existe")
	wheel.render_time(0, "", true)
	same(cells(id, scene, 0), [0, -1, -1], "rodada nova limpa a casa")
	# A cena acerta o relógio ao sair; com ele zerado, não há sorteio.
	scene._origin = Time.get_ticks_msec()
	scene.free()
	return true


func _keno() -> bool:
	var id := "keno"
	var scene: Node = await open("res://games/keno/KenoGame.tscn")
	var board: Control = scene.board
	same(cells(id, scene, 0), zeros(80), "espera: cartão vazio")
	board._selected.assign([3, 77])
	same(cells(id, scene, 0), zeros(80), "as escolhas não aparecem")
	var balls := [80, 1, 41, 3]
	for n in range(20, 36):
		balls.append(n)
	board.present({"picks": [3, 77], "result": {"drawn": balls, "hits": 1}}, true)
	var stage: Control = board._stage
	stage.set_process(false)
	same(cells(id, scene, 1), zeros(80), "sorteio decidido, nenhuma bola pousada")
	stage._process(0.45 + 0.38 + 0.16 + 0.05)
	var landed: int = board._drawn.size()
	check(landed > 0 and landed < 20, "sorteio pela metade")
	var wanted := zeros(80)
	for i in landed:
		wanted[balls[i] - 1] = i + 1
	same(cells(id, scene, 1), wanted, "só as bolas pousadas, em ordem")
	var queue: Array = stage._queue.duplicate()
	stage._queue[19] = 79
	board._selected.assign([5])
	same(cells(id, scene, 1), wanted, "fila e escolhas não contam")
	stage._queue.assign(queue)
	board._selected.assign([3, 77])
	stage._process(10.0)
	await process_frame
	for i in 20:
		wanted[balls[i] - 1] = i + 1
	same(cells(id, scene, 2), wanted, "as vinte bolas")
	board._drawn.append(80)
	same(sim.project(id, scene, 2), {}, "bola repetida")
	board._changed()
	same(cells(id, scene, 0), zeros(80), "cartão novo")
	scene.free()
	return true


func _baccarat() -> bool:
	var id := "baccarat"
	var scene: Node = await open("res://games/baccarat/BaccaratGame.tscn")
	var stage: Control = scene.board._stage
	check(stage.size.x >= 120 and stage.size.y >= 96, "mesa com tamanho de verdade")
	var none := [-1, -1, -1, -1, -1, -1]
	var left: Array = DEAL_A.left.map(code)
	var right: Array = DEAL_A.right.map(code)
	same(cells(id, scene, 0), none, "espera: mesa vazia")
	stage._prepare(DEAL_A)
	# Distribuição em passos de 0,34 s; viradas em 1,48, 1,84 e, na terceira, 2,54.
	for row: Array in [
		[0.0, none, "cartas na mão da crupiê"],
		[0.3, [0, -1, -1, -1, -1, -1], "a primeira carta, fechada"],
		[1.40, [0, 0, -1, 0, 0, -1], "quatro versos"],
		[1.75, [left[0], left[1], -1, 0, 0, -1], "uma mão aberta"],
		[2.15, [left[0], left[1], -1, right[0], right[1], -1], "a compra não é anunciada"],
		[2.53, [left[0], left[1], 0, right[0], right[1], -1], "terceira carta fechada"],
		[stage._duration, [left[0], left[1], left[2], right[0], right[1], -1], "tudo aberto"],
	]:
		stage._set_time(row[0])
		same(cells(id, scene, 1), row[1], row[2])
	stage.sweep(0.5)
	same(cells(id, scene, 2)[0], left[0], "recolhendo, ainda à vista")
	stage.sweep(1.0)
	same(cells(id, scene, 2), none, "recolhidas")
	for t: float in [0.3, 1.40]:
		stage._prepare(DEAL_A)
		stage._set_time(t)
		var first := cells(id, scene, 1)
		stage._prepare(DEAL_B)
		stage._set_time(t)
		same(cells(id, scene, 1), first, "outro resultado, a mesma vista em %s s" % t)
	scene.bets = {"banker": 9}
	same(cells(id, scene, 1), [0, 0, -1, 0, 0, -1], "as fichas não contam")
	scene.bets = {}
	stage.clear(false)
	same(cells(id, scene, 0), none, "mesa limpa")
	scene.free()
	return true


func _dragon_tiger() -> bool:
	var id := "dragon_tiger"
	var scene: Node = await open("res://games/dragon_tiger/DragonTigerGame.tscn")
	scene.set_process(false)
	var board: Control = scene.board
	var deal := {"left": [{"rank": 11, "suit": "D"}], "right": [{"rank": 12, "suit": "C"}],
		"left_score": 11, "right_score": 12, "winner": "tiger"}
	var other := {"left": [{"rank": 2, "suit": "S"}], "right": [{"rank": 1, "suit": "H"}],
		"left_score": 2, "right_score": 1, "winner": "dragon"}
	board.render_deal({}, 0.0, 0.0)
	same(cells(id, scene, 0), [-1, -1], "espera")
	board.render_deal({}, 0.0, 0.5)
	same(cells(id, scene, 0), [0, -1], "o primeiro verso")
	board.render_deal({}, 0.0, 1.0)
	same(cells(id, scene, 0), [0, 0], "dois versos")
	scene._deal = deal
	same(cells(id, scene, 1), [0, 0], "o par que a mesa já recebeu")
	scene._deal = {}
	for result: Dictionary in [other, deal]:
		board.render_deal(result, 0.5, 1.0)
		same(cells(id, scene, 1), [0, 0], "sorteado e fechado")
	board.render_deal(deal, 0.73, 1.0)
	same(cells(id, scene, 1), [code(deal.left[0]), 0], "só o Dragão virou")
	board.render_deal(deal, 1.0, 1.0)
	same(cells(id, scene, 2), [code(deal.left[0]), code(deal.right[0])], "as duas abertas")
	board.clear_table()
	same(cells(id, scene, 0), [-1, -1], "rodada nova")
	scene.free()
	return true


func _slots() -> bool:
	var id := "caca_niqueis"
	var scene: Node = await open("res://games/caca_niqueis/SlotsGame.tscn")
	var board: Control = scene.board
	same(board._config.lines.size(), 1, "uma linha só")
	var rest := [-1, -1, -1, 0, 1, 2, -1, -1, -1]
	same(cells(id, scene, 0), rest, "os rolos parados da abertura")
	board.present({"result": {"symbols": ["seven", "bell", "seven"], "multiplier": 0}}, true)
	var spin: Tween = board._animation
	spin.pause()
	same(cells(id, scene, 1), rest, "sorteado, os rolos ainda não saíram")
	spin.custom_step(0.7)
	var middle := cells(id, scene, 1)
	var wanted := [-1, -1, -1]
	for at: float in board._phase:
		wanted.append(posmod(roundi(at), board._symbols.size()))
	same(middle, wanted + [-1, -1, -1], "o símbolo que passa no centro")
	check(not board._landed, "ainda girando")
	spin.custom_step(10.0)
	await process_frame
	var line: Array = ["seven", "bell", "seven"].map(func(s: String) -> int: return board._symbols.find(s))
	same(cells(id, scene, 2), [-1, -1, -1] + line + [-1, -1, -1], "parados")
	scene.bets = {"stake": 50}
	same(cells(id, scene, 2), [-1, -1, -1] + line + [-1, -1, -1], "o valor da rodada não conta")
	scene.free()
	return true


func _fortune() -> bool:
	var id := "roda_da_fortuna"
	var scene: Node = await open("res://games/roda_da_fortuna/FortuneGame.tscn")
	var board: Control = scene.board
	same(cells(id, scene, 0), [0, -1], "espera: sem setor")
	board.present({"result": {"segment": 7, "half_units": 8}}, true)
	var spin: Tween = board._animation
	spin.pause()
	same(cells(id, scene, 1), [0, -1], "sorteado, a roda ainda não saiu")
	spin.custom_step(1.0)
	same(cells(id, scene, 1), [steps(board._rotor.rotation), -1], "girando, só o ângulo")
	spin.custom_step(2.5)
	same(cells(id, scene, 1)[1], -1, "quase parada ainda não é resultado")
	spin.custom_step(10.0)
	await process_frame
	# Setores de 30 graus: -210 graus são 150, ou 50 passos.
	same(cells(id, scene, 2), [50, 7], "parada no setor")
	board.present({"result": {"segment": 2, "half_units": 4}}, true)
	board._animation.pause()
	same(cells(id, scene, 1), [50, -1], "o giro seguinte apaga o setor")
	scene.free()
	return true


func _video_poker() -> bool:
	var id := "video_poker"
	load("res://shared/3d/Quality3D.gd").set_reduced_motion(false)
	var scene: Node = await open("res://games/video_poker/VideoPokerGame.tscn")
	same(cells(id, scene, 0), zeros(5), "espera: cinco versos")
	scene.deck = load("res://shared/core_engine/cards/Deck.gd").create_standard_52(true)
	# Sem passar pelo botão: nenhuma ficha da mesa muda de lugar.
	scene.player_hand.cards = scene.deck.draw_many(5)
	same(cells(id, scene, 0), zeros(5), "mão comprada, nada na mesa")
	scene._deal(false)
	same(cells(id, scene, 1), [-1, -1, -1, -1, -1], "antes de a primeira carta sair")
	var hand: Array = scene.player_hand.cards
	scene.player_hand.cards = scene.deck.draw_many(5)
	same(cells(id, scene, 1), [-1, -1, -1, -1, -1], "a mão da mesa não conta")
	scene.player_hand.cards = hand
	await _watch(scene, [0, 1, 2, 3, 4])
	var limit := Time.get_ticks_msec() + 8000
	while scene.game_phase != "hold" and Time.get_ticks_msec() < limit:
		await process_frame
	same(scene.game_phase, "hold", "distribuição completa")

	var open_hand := cells(id, scene, 1)
	for i in 2:
		scene._set_held(i, true)
	scene.current_bet = 25
	scene.chips = 999
	same(cells(id, scene, 1), open_hand, "marcar cartas e mexer nas fichas não muda a vista")
	for i in [2, 3, 4]:
		scene.player_hand.cards[i] = scene.deck.draw()
	same(cells(id, scene, 1), open_hand, "a troca decidida ainda não está na mesa")
	# A cena para antes de avaliar a mão: nenhum resultado é registrado.
	scene._result_reported = true
	scene._deal(true)
	same(cells(id, scene, 1), [open_hand[0], open_hand[1], -1, -1, -1], "as trocadas saem")
	await _watch(scene, [2, 3, 4])
	var final := cells(id, scene, 2)
	same(final.slice(0, 2), open_hand.slice(0, 2), "as retidas ficam")
	check(final.slice(2) != open_hand.slice(2), "as novas aparecem")
	# O mesmo `setup` da volta à espera. Chamar a volta inteira aqui reabriria a
	# rodada com a distribuição pendente, e a cena registraria uma partida.
	for card: Node3D in scene.cards_3d:
		card.setup("A", "S", false)
	same(cells(id, scene, 0), zeros(5), "rodada nova, cinco versos")
	scene.free()
	return true


## Acompanha quadro a quadro: a carta só aparece depois de passar da metade da
## virada, e antes disso trocar o valor guardado nela não muda a vista.
func _watch(scene: Node, moving: Array) -> void:
	var wanted: Array = scene.player_hand.cards.map(func(card: Variant) -> int:
		return (card.suit - 1) * 13 + (1 if card.value == 14 else card.value))
	var backs := 0
	var early := 0
	var leaked := 0
	var limit := Time.get_ticks_msec() + 8000
	var shown: Array = []
	while shown != wanted and Time.get_ticks_msec() < limit:
		await process_frame
		shown = cells("video_poker", scene, 1)
		if shown.size() != 5:
			return
		for i: int in moving:
			var card: Node3D = scene.cards_3d[i]
			var turned: bool = card.visible and card.is_face_up and absf(card.rotation_degrees.z) < 90.0
			if turned:
				early += int(shown[i] != wanted[i])
				continue
			early += int(shown[i] > 0)
			backs += int(shown[i] == 0)
			var rank: String = card.rank
			card.rank = "K" if rank != "K" else "2"
			leaked += int(sim.project("video_poker", scene, 1).cells != shown)
			card.rank = rank
	same(shown, wanted, "todas as cartas abertas")
	same([early, leaked], [0, 0], "nenhuma carta antes da hora")
	check(backs > 0, "os versos foram vistos")


## A carteira nativa, e não só o que a tela mostra, termina como começou.
func _ledger() -> bool:
	var wallet := root.get_node("WalletService")
	check(wallet.network == null, "nenhuma conexão da carteira")
	check(_ledger_before != "", "carteira de teste legível")
	same(wallet._backend.snapshot(), _ledger_before, "nenhum lançamento na carteira")
	return true


func _export() -> bool:
	for id: String in sim.NEEDS:
		check(_fixtures.any(func(line: String) -> bool: return line.contains("\"playtable/%s\"" % id)),
			"exemplos de " + id)
	var path := OS.get_environment("TV_FIXTURES")
	if path == "":
		return true
	# Outras suítes podem usar o mesmo arquivo: acrescenta, nunca apaga.
	var file := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	check(file != null, "TV_FIXTURES gravável: " + path)
	if file != null:
		file.seek_end()
		for line in _fixtures:
			file.store_line(line)
		file.close()
	return true
