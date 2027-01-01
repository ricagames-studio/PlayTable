extends SceneTree

## O publicador da TV contra um serviço de mentira, com sockets de verdade.
##
##   godot --headless --path . -s tests/net/tv_publisher.gd
##
## Sai com 0 quando tudo passa e 1 no primeiro caso que falhar.

const Fake := preload("res://tests/net/tv_fake.gd")
const TVPublisher := preload("res://core/net/TVPublisher.gd")

const GAME := "playtable/quatro_em_linha"

var _fake := Fake.new()
var _tv: TVPublisher
var _secret := "ab".repeat(32)
var _failures := 0

## O serviço: a sequência que ele guarda e o que decidiu fazer com cada envio.
var _granted := true
var _silent := false
var _stored := 0
var _refused := 0
var _logins: Array[String] = []
var _accepted: Array[Dictionary] = []
var _arrivals: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	_check_schema()
	_check_views()
	_check(_fake.open(48740), "o serviço de teste abriu")
	_fake.text.connect(_on_text)
	await _check_stream()
	await _check_grant_race()
	await _check_reconnection()
	await _check_restart()
	await _check_queue()
	_fake.close()
	print("TV publisher: ", "ok" if _failures == 0 else "%d falha(s)" % _failures)
	quit(0 if _failures == 0 else 1)


# --------------------------------------------------------------------- esquema

func _check_schema() -> void:
	_check(TVPublisher.valid(GAME, _after([])), "mesa vazia")
	_check(TVPublisher.valid(GAME, _after([3])), "uma ficha")
	_check(TVPublisher.valid(GAME, _after([0, 1, 0, 1, 0, 1, 0])), "vitória vermelha na vertical")
	_check(TVPublisher.valid(GAME, _after([6, 0, 1, 0, 1, 0, 1, 0])), "vitória amarela na vertical")
	_check(TVPublisher.valid(GAME, _after([0, 0, 1, 1, 2, 2, 3])), "vitória na horizontal")
	_check(TVPublisher.valid(GAME, _after([0, 1, 1, 2, 2, 3, 2, 3, 3, 6, 3])), "vitória na diagonal")
	_check(TVPublisher.valid(GAME, _draw()), "empate")

	_check(not TVPublisher.valid("playtable/xadrez", _after([])), "esquema de outro jogo")
	_refuse("campo extra", {"name": "Rico"})
	_refuse("vez errada", {"turn": 2})
	_refuse("vez de texto", {"turn": "1"})
	_refuse("vitória sem linha", {"turn": 0, "result": "red"})
	_refuse("empate com casa livre", {"turn": 0, "result": "draw"})
	_refuse("resultado desconhecido", {"result": "paused"})
	_refuse("grade curta", {"board": [0, 0, 0]})
	_refuse("grade que não é lista", {"board": "0"})
	for bad: Variant in [3, -1, 1.0, "1", null, true]:
		_refuse("casa %s" % str(bad), {"board": _board_with({41: bad}), "turn": 2})
	_refuse("ficha no ar", {"board": _board_with({0: 1}), "turn": 2})
	_refuse("vermelhas demais", {"board": _board_with({41: 1, 40: 1})})
	_refuse("amarelo antes", {"board": _board_with({41: 2})})
	var lacking := _after([])
	lacking.erase("turn")
	_check(not TVPublisher.valid(GAME, lacking), "falta um campo")
	var won := _after([0, 1, 0, 1, 0, 1, 0])
	won["result"] = "playing"
	won["turn"] = 2
	_check(not TVPublisher.valid(GAME, won), "seguir jogando depois da vitória")


## Os outros 27 jogos em rede mandam só a `view`.
func _check_views() -> void:
	var games: Array = GameDefinition.TV_GAMES.values()
	_check(games.size() == 28, "28 jogos na TV: %d" % games.size())
	for game: String in games:
		_check(TVPublisher.valid(game, _view(1)) == (game != GAME), "vista de " + game)
	for game: String in ["playtable/hanoi", "playtable/roleta_americana", "playtable/", "sinuca", "outro/sinuca", ""]:
		_check(not TVPublisher.valid(game, _view(1)), "jogo fora da TV: '%s'" % game)
	var pool := "playtable/sinuca"
	_check(not TVPublisher.valid(pool, {}), "sem vista")
	_check(not TVPublisher.valid(pool, _view(1).merged({"name": "Rico"})), "campo fora da vista")
	_check(not TVPublisher.valid(pool, _view(128)), "casa fora da faixa")
	_check(not TVPublisher.valid(pool, _view(1.0)), "casa que não é inteira")
	var extra := _view(1)
	extra.view["hand"] = [1]
	_check(not TVPublisher.valid(pool, extra), "campo a mais na vista")

	# Mesa em movimento com o serviço fora: pula o meio e guarda a mais nova.
	var tv := TVPublisher.new("http://127.0.0.1:1", pool, "0123456789abcdef".repeat(2), 1, _secret)
	for cell in 40:
		_check(tv.publish(_view(cell)), "vista aceita")
	_check(tv._pending.size() == TVPublisher.VIEW_QUEUE, "fila curta nas vistas")
	_check(tv._pending[-1] == _view(39), "a vista mais nova fica")


func _view(cell: Variant) -> Dictionary:
	return {"view": {"family": "grid", "rows": 1, "cols": 2, "cells": [cell, 0], "turn": 1,
		"scores": [0, 0], "finished": false}}


func _refuse(what: String, changes: Dictionary) -> void:
	_check(not TVPublisher.valid(GAME, _after([]).merged(changes, true)), "recusa: " + what)


# --------------------------------------------------------------------- ligação

func _check_stream() -> void:
	_fresh(1)
	var plays: Array = []
	_tv.publish(_after(plays))
	for col in [3, 3, 4, 2]:
		plays.append(col)
		_check(_tv.publish(_after(plays)), "posição aceita")
		_check(_tv.publish(_after(plays)), "repetida não é erro")
	await _until(func() -> bool: return _tv.drained(), "tudo confirmado")
	_check(_logins == [_secret], "a credencial vai uma vez, na primeira mensagem")
	_check(_seqs() == [1, 2, 3, 4, 5], "sequência sem buraco nem repetida: %s" % str(_seqs()))
	if _accepted.is_empty():
		return
	var keys := _accepted[-1].keys()
	keys.sort()
	_check(keys == ["board", "game", "generation", "result", "seq", "turn", "v"], "envelope exato")
	_check(_shown() == _after(plays), "a última posição é a da mesa")
	# Quatro intervalos de 100 ms, com folga para o quadro em que cada um chega.
	_check(_arrivals[-1] - _arrivals[0] >= 340, "no máximo 10 por segundo")
	var ws := _tv.stop()
	_check(ws != null and _tv.stop() == null, "parar devolve o socket uma vez")
	await _until(func() -> bool:
		ws.poll()
		return ws.get_ready_state() == WebSocketPeer.STATE_CLOSED, "fechamento limpo", false)


func _check_grant_race() -> void:
	_fresh(2)
	_granted = false
	_tv.publish(_after([]))
	await _until(func() -> bool: return _refused >= 2, "recusado enquanto a concessão não chega")
	_tv.publish(_after([1]))
	_granted = true
	await _until(func() -> bool: return _tv.drained(), "entra quando ela chega")
	_check(_seqs() == [1, 2], "a corrida não gastou números: %s" % str(_seqs()))
	_tv.stop()


func _check_reconnection() -> void:
	_fresh(3)
	_tv.publish(_after([]))
	await _until(func() -> bool: return _tv.drained(), "primeira posição")
	# A posição chega, mas a confirmação se perde na queda.
	_silent = true
	_tv.publish(_after([5]))
	await _until(func() -> bool: return _stored == 2, "segunda posição")
	_fake.drop()
	_silent = false
	_tv.publish(_after([5, 5]))
	await _until(func() -> bool: return _tv.drained(), "volta sozinho")
	_check(_seqs() == [1, 2, 3], "nada perdido nem duplicado: %s" % str(_seqs()))
	_check(_shown() == _after([5, 5]), "a mesa de agora")
	_tv.stop()


## O serviço reinicia sem memória: a mesma mesa volta como base nova.
func _check_restart() -> void:
	_fresh(4)
	_tv.publish(_after([]))
	_tv.publish(_after([0]))
	await _until(func() -> bool: return _tv.drained(), "duas posições")
	_fake.drop()
	_stored = 0
	_accepted.clear()
	await _until(func() -> bool: return _accepted.size() == 1 and _tv.drained(), "base nova")
	_check(_seqs() == [1] and _shown() == _after([0]), "seq 1 com a posição atual")
	_tv.publish(_after([0, 1]))
	await _until(func() -> bool: return _tv.drained(), "e a partida segue")
	_check(_seqs() == [1, 2], "sequência retomada")
	_tv.stop()


## Com o serviço fora, a fila não cresce e a posição mais nova não se perde.
func _check_queue() -> void:
	_fresh(5)
	var plays: Array = []
	for col in [0, 1, 2, 3, 4, 5, 6]:
		for turn in 6:
			plays.append(col)
			if _after(plays)["result"] != "playing":
				plays.pop_back()
				break
			_tv.publish(_after(plays))
	_check(plays.size() > 0 and _tv._pending.size() <= TVPublisher.MAX_QUEUE, "fila limitada")
	_check(_tv._pending[-1] == _after(plays), "a mais nova fica")
	_tv.stop()


# --------------------------------------------------------------------- serviço

func _on_text(peer: WebSocketPeer, info: Dictionary) -> void:
	if info.has("publisher"):
		_logins.append(str(info["publisher"]))
		if not _granted:
			_refused += 1
			peer.send_text('{"error":"unauthorized"}')
		return
	if not _granted:
		return
	var number := int(info.get("seq", 0))
	if number == _stored + 1:
		_stored = number
		_accepted.append(info)
		_arrivals.append(Time.get_ticks_msec())
	elif number > _stored:
		peer.send_text('{"error":"base_required"}')
		return
	if not _silent:
		peer.send_text(JSON.stringify({"ack": number}))


func _fresh(generation: int) -> void:
	_granted = true
	_silent = false
	_stored = 0
	_refused = 0
	_logins.clear()
	_accepted.clear()
	_arrivals.clear()
	_tv = TVPublisher.new("http://127.0.0.1:%d" % _fake.port, GAME, "0123456789abcdef".repeat(2),
		generation, _secret)


func _seqs() -> Array:
	return _accepted.map(func(info: Dictionary) -> int: return int(info["seq"]))


## A última posição recebida, sem o cabeçalho e com os inteiros de volta.
func _shown() -> Dictionary:
	if _accepted.is_empty():
		return {}
	var info: Dictionary = _accepted[-1]
	return {"board": (info["board"] as Array).map(func(cell: Variant) -> int: return int(cell)),
		"turn": int(info["turn"]), "result": str(info["result"])}


# ----------------------------------------------------------------------- mesas

## A posição depois de soltar fichas nestas colunas, pelas regras do jogo.
func _after(plays: Array) -> Dictionary:
	var rules: GDScript = load("res://games/quatro_em_linha/ConnectFourRules.gd")
	var grid: RefCounted = load("res://shared/core_engine/board/Grid2D.gd").new(6, 7, 0)
	var player := 1
	var result := "playing"
	for col: int in plays:
		var row: int = rules.drop_piece(grid, col, player)
		if rules.check_win(grid, row, col, player):
			result = "red" if player == 1 else "yellow"
		elif rules.is_full(grid):
			result = "draw"
		player = 3 - player
	return {"board": Array(grid.cells).duplicate(), "turn": player if result == "playing" else 0, "result": result}


## Grade cheia sem quatro em linha: pares de fileiras trocadas, e um canto
## virado para dar vinte e uma fichas de cada cor.
func _draw() -> Dictionary:
	var board: Array = []
	for row in 6:
		for col in 7:
			board.append(1 + (col + (row >> 1)) % 2)
	board[0] = 2
	return {"board": board, "turn": 0, "result": "draw"}


func _board_with(cells: Dictionary) -> Array:
	var board: Array = []
	board.resize(42)
	board.fill(0)
	for cell: int in cells:
		board[cell] = cells[cell]
	return board


# ------------------------------------------------------------------- auxiliares

func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		printerr("FALHOU: ", what)


func _until(ready: Callable, what: String, polling: bool = true) -> void:
	var limit := Time.get_ticks_msec() + 15_000
	while not ready.call():
		if Time.get_ticks_msec() > limit:
			_check(false, "tempo esgotado: " + what)
			return
		_fake.poll()
		if polling:
			_tv.poll()
		await process_frame
