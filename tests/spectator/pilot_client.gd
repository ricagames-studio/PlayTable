extends SceneTree
## One real PlayTable client for pilot.py. Files synchronize the two players
## with the independent viewer, never carrying room credentials to that viewer.

var net: Node
var table: Node
var seat := int(OS.get_environment("TVTEST_SEAT"))
var folder := OS.get_environment("TVTEST_DIR")
var grid := OS.get_environment("TVTEST_MODE") == "grid"


func _initialize() -> void:
	_run.call_deferred()


func _write(name: String, content: String = "ok") -> void:
	var f := FileAccess.open(folder.path_join(name), FileAccess.WRITE)
	f.store_string(content)
	f.close()


func _wait_for(name: String) -> void:
	while not FileAccess.file_exists(folder.path_join(name)):
		await process_frame


func _run() -> void:
	if not OS.get_environment("PLAYTABLE_API").begins_with("http://127.0.0.1:") or folder.is_empty():
		quit(2)
		return
	Engine.max_fps = 60
	net = root.get_node("NetworkManager")
	net.failed.connect(func(reason: String) -> void: print("room failed ", reason))
	net.state_changed.connect(func(status: int) -> void: print("room status ", status))
	net.tv_changed.connect(func() -> void: print("TV ", net.tv_status))
	if seat == 1:
		net.connect_online("jogo_da_velha" if grid else "quatro_em_linha", "", 2)
		while not net.in_lobby():
			await process_frame
		_write("room", net.room_code)
		while net.players.size() < 2 and not net.is_active():
			await process_frame
		if not net.is_active():
			net.start_match()
	else:
		await _wait_for("room")
		net.connect_online("", FileAccess.get_file_as_string(folder.path_join("room")))
	while not net.is_active() or net._table == null:
		await process_frame
	table = net._table
	if not net.tv_supported():
		push_error("Piloto sem capacidade de TV")
		quit(3)
		return
	if seat == 2:
		await _wait_for("agree")
	net.set_tv_consent(true, grid)
	_write("accepted-%d" % seat)
	while net.tv_link().is_empty():
		await process_frame
	if seat == 1:
		_write("viewer", net.tv_link())
	for move in range(1, 6 if grid else 8):
		if move == 5 and seat == 2 and OS.get_environment("TVTEST_MODE") == "revoke":
			await _wait_for("revoke")
			net.set_tv_consent(false)
		await _wait_for("play-%d" % move)
		var side := 1 if move % 2 == 1 else 2
		if net.local_side() == side:
			while table.net_busy():
				await process_frame
			if grid:
				table._on_cell_pressed([0, 3, 1, 4, 2][move - 1])
			else:
				table._on_col_pressed(side - 1)
		var cells: Array[int] = []
		while true:
			cells.clear()
			if grid:
				cells.assign(table.board.cells)
			else:
				for row in 6:
					for col in 7:
						cells.append(table.board.get_cell(row, col))
			if cells.count(0) == (9 if grid else 42) - move and not table.net_busy():
				break
			await process_frame
		_write("board-%d-%d" % [seat, move], JSON.stringify(cells))
	await _wait_for("done")
	net.leave()
	# Assim como em tests/gdscript/release_audio.gd, libere os efeitos antes de sair.
	for player in root.get_node("AudioManager").sfx_players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	await create_timer(0.25).timeout
	quit(0)
