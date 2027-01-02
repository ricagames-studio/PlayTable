extends SceneTree

## Integração local dos 17 convites da TV. A entrada contém apenas vistas sanitizadas.
const Client := preload("res://core/spectator/TVPrivateSession.gd")
const Protocol := preload("res://core/spectator/TVPrivateProtocol.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	var endpoint := OS.get_environment("PLAYTABLE_TV_BASE")
	var folder := OS.get_environment("TV_TEST_SYNC")
	if not endpoint.begins_with("http://127.0.0.1:") or not endpoint.get_slice(":", 2).is_valid_int():
		quit(2)
		return
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string(folder + "/input.json"))
	if cases.size() != 18:
		quit(3)
		return
	for i in cases.size():
		var game: String = cases[i][0]
		var client := Client.new()
		if not Protocol.is_visual(game) or client.start_visual(false, game) or not client.start_visual(true, game):
			quit(4)
			return
		var frames: Array = cases[i][1]
		for j in frames.size():
			var state: Dictionary = frames[j]
			# JSON do Godot lê números como float. As projeções da mesa usam inteiros.
			for field in ["rows", "cols", "turn"]:
				state[field] = int(state[field])
			for field in ["cells", "scores"]:
				state[field] = state[field].map(func(value: float) -> int: return int(value))
			client.set_view(state)
			var end := Time.get_ticks_msec() + 30000
			var given := j > 0
			while not FileAccess.file_exists(folder + "/read%d-%d" % [i, j]):
				client.poll()
				if not client.is_active() or Time.get_ticks_msec() > end:
					printerr(game, " não entregou a posição ", j)
					quit(5)
					return
				if not given and not client.link().is_empty():
					var link := FileAccess.open(folder + "/link" + str(i), FileAccess.WRITE)
					link.store_string(client.link())
					link.close()
					given = true
				await process_frame
		client.stop()
		while not client.is_settled():
			client.poll()
			await process_frame
		if not client.link().is_empty():
			quit(6)
			return
	quit(0)
