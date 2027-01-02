extends SceneTree

## Base dos testes solo da TV. Não é um teste: rode `solo_tv_boards.gd` e
## `solo_tv_cards.gd`.
##
## O save vai para um arquivo próprio antes de abrir qualquer cena, porque o
## Caça-palavras apaga a partida guardada ao começar outra. Nenhum caso chega a
## `finish_game()`: o fim é posto direto no estado.

const SAVE := "user://test_save/solo_tv.json"
const LIMIT := 120.0

## Sem tipo: os scripts entram por `load()`, depois dos autoloads.
var solo
var format
var checks := 0
var failures := 0


## Qualquer cena sem os campos do jogo.
class Bare extends Node:
	var game_id := ""
	var game_over := false


func cases() -> Array[Callable]:
	return []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Um erro no meio de um caso não pode deixar o processo aberto.
	create_timer(LIMIT).timeout.connect(func() -> void:
		printerr("SOLO_TV tempo esgotado")
		quit(2))
	await process_frame
	root.get_node("SaveManager").setup(SAVE)
	root.get_node("DifficultyManager").reload()
	root.get_node("SceneManager").process_mode = Node.PROCESS_MODE_DISABLED
	root.get_node("GameEventBus").set_block_signals(true)
	TranslationServer.set_locale("pt_BR")
	solo = load("res://core/spectator/TVSolo.gd")
	format = load("res://core/spectator/TVBoardView.gd")
	var profile: Node = root.get_node("PlayerProfile")
	var progress := [profile.lifetime_xp, profile.per_game.duplicate(true)]
	for test: Callable in cases():
		var before := failures
		# O caso que morre num erro de script devolve nulo.
		var done: Variant = await test.call()
		check(done == true, "%s chegou ao fim" % test.get_method())
		print("%s %s" % ["ok  " if failures == before else "FAIL", test.get_method()])
	same([profile.lifetime_xp, profile.per_game], progress, "progresso inalterado")
	# A última cena pode fechar no mesmo quadro em que dispara um efeito.
	# Aguarde a parada do mixer como na suíte GUT.
	for player in root.get_node("AudioManager").sfx_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	await create_timer(0.25).timeout
	print("SOLO_TV %d verificações, %d falhas" % [checks, failures])
	quit(1 if failures or checks < 2 else 0)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("  falhou: ", what)


func same(got: Variant, wanted: Variant, what: String) -> void:
	check(got == wanted, "%s\n    veio     %s\n    esperado %s" % [what, got, wanted])


## A cena de verdade, com o relógio parado em zero.
func open(path: String) -> Node:
	var scene: Node = load(path).instantiate()
	root.add_child(scene)
	for i in 5:
		await process_frame
	for property: String in ["shell", "game_shell"]:
		var shell: Variant = scene.get(property)
		if shell != null:
			shell.timer.stop()
			shell.timer.elapsed_time = 0.0
	return scene


## A vista da mesa, que tem de existir, obedecer ao contrato, não depender de
## quantas vezes foi lida e não dar acesso ao estado da cena.
func see(table: Node) -> Dictionary:
	var view: Dictionary = solo.project(table.game_id, table)
	if not view.is_empty() and OS.get_environment("TVTEST_EXPORT") == "1":
		print("VIEW ", JSON.stringify({"v": 1, "game": "playtable/" + str(table.game_id),
			"generation": 1, "seq": 1, "view": view}))
	check(format.is_valid(view), "%s: vista válida, veio %s" % [table.game_id, view])
	if view.is_empty():
		# Um molde vazio deixa o caso seguir e contar as outras falhas.
		return format.make("grid", 16, 16, zeros(256), 0, [0, 0, 0, 0], false)
	var copy := view.duplicate(true)
	view.cells.fill(99)
	view.scores.fill(99)
	same(solo.project(table.game_id, table), copy, "%s: a leitura não muda a mesa" % table.game_id)
	return copy


## Encerrada, a mesa mantém as casas e ninguém tem a vez.
func ended(table: Node) -> void:
	table.game_over = true
	var view := see(table)
	same([view.finished, view.turn], [true, 0], "%s: encerrada" % table.game_id)


func zeros(count: int) -> Array:
	var out: Array = []
	out.resize(count)
	out.fill(0)
	return out
