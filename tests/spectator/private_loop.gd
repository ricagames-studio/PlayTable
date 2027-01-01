extends SceneTree

## Produtor de teste isolado. O serviço e os leitores são geridos por private_loop.py.
const Client := preload("res://core/spectator/TVPrivateSession.gd")

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	var base := OS.get_environment("PLAYTABLE_TV_BASE")
	if not base.begins_with("http://127.0.0.1:") or not base.trim_prefix("http://127.0.0.1:").is_valid_int():
		quit(2)
		return
	var limit := 2 if OS.get_environment("TV_TEST_ONE") == "1" else 8
	for kind in range(1, limit):
		var client := Client.new()
		if client.start(false, kind) or not client.start(true, kind):
			quit(3)
			return
		var deadline := Time.get_ticks_msec() + 15000
		while client.link().is_empty() and client.is_active() and Time.get_ticks_msec() < deadline:
			client.poll()
			await process_frame
		if client.link().is_empty():
			quit(4)
			return
		var dir := OS.get_environment("TV_TEST_SYNC")
		var invitation := FileAccess.open(dir + "/link" + str(kind), FileAccess.WRITE)
		invitation.store_string(client.link())
		invitation.close()
		for step in [0, 1, 2]:
			client.set_phase(step)
			var marker := dir + "/read%d-%d" % [kind, step]
			deadline = Time.get_ticks_msec() + 65000
			while not FileAccess.file_exists(marker):
				if not client.is_active() or Time.get_ticks_msec() >= deadline:
					quit(5)
					return
				client.poll()
				await process_frame
		client.stop()
		while not client.is_settled():
			client.poll()
			await process_frame
		if not client.link().is_empty():
			quit(6)
			return
	print("private_loop: ", limit - 1, " sessões revogadas")
	quit(0)
