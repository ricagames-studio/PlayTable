extends SceneTree

## Cliente das quatro modalidades individuais após três partidas verificadas.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 30
	var wallet = root.get_node("WalletService")
	root.get_node("SceneManager").process_mode = Node.PROCESS_MODE_DISABLED
	root.get_node("GameEventBus").set_block_signals(true)
	if not await preload("res://tests/progress_client.gd").prepare(self):
		quit(2)
		return
	print("KENO ", JSON.stringify(wallet.game_config("keno")))
	var receipts := []
	for play in [
		["keno", {"stake": 1}, [1, 42, 80]],
		["baccarat", {"banker": 1}, []],
		["caca_niqueis", {"stake": 1}, []],
		["roda_da_fortuna", {"stake": 1}, []],
	]:
		var before: int = wallet.balance()
		var receipt: Dictionary = await wallet.play_round(play[0], play[1], play[2])
		if receipt.has("error") or receipt.get("game") != play[0]:
			printerr(play[0], " ", receipt.get("error", "missing receipt"))
			quit(3)
			return
		if receipt.bets != play[1] or receipt.picks != play[2] or receipt.result.is_empty() \
				or receipt.net != receipt.payout - receipt.stake or receipt.balance != before + receipt.net \
				or wallet.balance() != receipt.balance or receipt.balance < 0:
			quit(4)
			return
		receipts.push_front(receipt)
	if wallet.history() != receipts:
		quit(5)
		return
	print("ROUNDS ", JSON.stringify(receipts))
	quit(0)
