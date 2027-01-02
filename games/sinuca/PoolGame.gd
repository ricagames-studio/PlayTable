extends BaseGame

const Table := preload("PoolTable.gd")
const Hud := preload("PoolHud.gd")
const Sounds := preload("PoolAudio.gd")
const Tournament := preload("PoolTournament.gd")
const NAMES := ["Yumi", "Léo", "Clara", "Raul"]
const ROUNDS := ["POOL_ROUND", "POOL_SEMI", "POOL_FINAL"]
const KEYS := ["pool_cloth", "pool_cue"]
const FREE := -2
const TAP_SLOP := 8.0
const BALL_GRIP := 22.0
const MIN_PULL := 0.065
const FULL_PULL := 0.38
const RECORDS := ["pool_matches", "pool_wins", "pool_run", "pool_titles"]
const GOALS := [1, 3, 1]

var engine
var cup: Tournament
@onready var table := Table.new()
@onready var hud := Hud.new()
@onready var sounds := Sounds.new()
var state: Dictionary
var points := PackedVector2Array()
var aim := Vector2.RIGHT
var power := 0.88
var english := Vector2.ZERO
var called := -1
var mode := "POOL_AI"
var vs_ai := true
var level := 1
var stage := 0
var recording: Array[PackedVector2Array] = []

var _moving := false
var _delay := 0.0
var _think := 0.0
var _plan := PackedFloat64Array()
var _start_aim := Vector2.RIGHT
var _ticks := 0.0
var _replay := -1.0
var _record_tick := 0
var _last_command := PackedFloat64Array()
var _finger := FREE
var _gesture := ""
var _origin := Vector2.ZERO
var _before := Vector2.ZERO
var _old_power := 0.0
var _grab_aim := Vector2.RIGHT
var _release_pull := 0.0
var _cloth := 0
var _shaft := 0
var _orientation := -1
var _msaa := -1
var _canvas := Vector2i.ZERO


func _ready() -> void:
	if get_viewport() == get_window():
		_canvas = get_window().content_scale_size
	if OS.has_feature("mobile"):
		if RenderingServer.get_current_rendering_method() == "gl_compatibility":
			_msaa = get_viewport().msaa_3d
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		_orientation = DisplayServer.screen_get_orientation()
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR)
	env_3d = $TabletopEnvironment3D
	use_room(Color("11252b"))
	env_3d.table_felt.hide()
	# As bolas já têm sombras de contato, e o salão substitui o céu.
	# O ambiente aqui é a cópia local criada por use_room.
	env_3d.key_light.shadow_enabled = false
	env_3d.world_env.environment.sky = null
	env_3d.world_env.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	engine = ClassDB.instantiate("PlayTablePool")
	add_child(table)
	state = JSON.parse_string(engine.state())
	table.build(state.radius)
	add_child(hud)
	hud.build(self, table)
	add_child(sounds)
	status_label = hud.status
	_cloth = clampi(int(SaveManager.get_setting(KEYS[0], 0)), 0, 2)
	_shaft = int(SaveManager.get_setting(KEYS[1], 0))
	if not unlocked(_shaft):
		_shaft = 0
	table.style(_cloth, _shaft)
	top_bar.layout_changed.connect(func(_metrics): _layout.call_deferred())
	resized.connect(_layout.call_deferred)
	_layout.call_deferred()
	_start_new_game()
	begin_match("online" if net_active() else "solo")


func _exit_tree() -> void:
	super()
	if _canvas != Vector2i.ZERO:
		get_window().content_scale_size = _canvas
	if _msaa != -1:
		get_viewport().msaa_3d = _msaa as Viewport.MSAA
	if _orientation != -1:
		DisplayServer.screen_set_orientation(_orientation as DisplayServer.ScreenOrientation)


# Com o modo expand, uma janela deitada herdaria os 1280 pontos de
# altura do menu em pé, reduzindo todos os alvos de toque pela metade.
static func oriented_canvas(original: Vector2i, pixels: Vector2i) -> Vector2i:
	if (pixels.x > pixels.y) != (original.x > original.y):
		return Vector2i(original.y, original.x)
	return original


func _layout() -> void:
	if not is_inside_tree():
		return
	if _canvas != Vector2i.ZERO:
		var window := get_window()
		var target := oriented_canvas(_canvas, window.size)
		if target != window.content_scale_size:
			window.content_scale_size = target
			_layout.call_deferred()
			return
	cancel_input()
	var metrics := get_mobile_hud_metrics()
	var area := metrics.content_rect
	area.end.y = size.y - metrics.safe_insets.w
	hud.layout(area)
	preview()


func unlocked(cue: int) -> bool:
	if cue < 0 or cue >= Table.CUES.size():
		return false
	return cue < 3 or int(PlayerProfile.get_stat(RECORDS[cue - 2])) >= GOALS[cue - 3]


func change_style(group: int, value: int) -> void:
	if group == 1 and not unlocked(value):
		return
	if group == 0:
		_cloth = value
	else:
		_shaft = value
	SaveManager.set_setting(KEYS[group], value)
	table.style(_cloth, _shaft)


func training() -> bool:
	return mode == "POOL_PRACTICE" and not net_active()


func computer() -> bool:
	return mode in ["POOL_AI", "POOL_CUP"] and not net_active()


func _start_new_game() -> void:
	cancel_input()
	game_over = false
	_moving = false
	_delay = 0
	_think = 0
	_replay = -1
	recording.clear()
	aim = Vector2.RIGHT
	power = 0.88
	vs_ai = computer()
	level = DifficultyManager.get_level(game_id)
	if mode == "POOL_CUP":
		level = [3,6,9][stage]
	var rival := clampi((level - 1) / 3, 0, 3)
	hud.seat.persona = rival + 1
	hud.seat.title = NAMES[rival]
	hud.seat.caption = tr("POOL_LEVEL") % level
	hud.seat.winner = false
	cup = null
	if net_server():
		if NetworkManager.server_view.cup != null:
			cup = Tournament.new()
			cup.project(NetworkManager.server_view, net_seat())
			engine = cup.boards[cup.featured]
		else:
			_load_position()
	elif net_seats() > 2 and NetworkManager.humans() >= 2:
		var seats := PackedInt32Array()
		for id in range(1, net_seats() + 1):
			if NetworkManager.has_human(id):
				seats.append(id)
		cup = Tournament.new()
		cup.start(seats, NetworkManager.round_seed, net_seat())
		engine = cup.boards[cup.featured]
	else:
		engine.new_rack(training(), NetworkManager.round_seed if net_active() else randi())
	_sync_turn()
	_layout.call_deferred()


func request_mode(next: String) -> void:
	var action := func() -> void:
		stage = 0
		mode = next
		restart_game()
	if not game_over and not training() and (state.shots > 0 or busy()):
		_confirm_restart(action)
	else:
		action.call()


func _sync_turn() -> void:
	var previous_group: int = int(state.groups[0])
	state = JSON.parse_string(engine.state())
	if previous_group != state.groups[0]:
		_layout.call_deferred()
	points = engine.positions()
	called = -1
	english = Vector2.ZERO
	if state.shots > 0:
		power = 0.46
		# Posiciona o taco na direção de uma bola legal próxima.
		var best := INF
		for i in range(1, 16):
			if points[i].x > 2 or not _target(i):
				continue
			var distance := points[0].distance_squared_to(points[i])
			if distance < best:
				aim = points[0].direction_to(points[i])
				best = distance
	table.sync(points, false, state.pockets)
	_score()
	if cup != null and state.winner != 0:
		if not net_server():
			cup.settle(cup.featured, int(state.winner))
		_update_cup()
		return
	if state.winner != 0:
		_finish()
	elif computer() and state.turn == 2:
		_plan = engine.plan(level)
		_start_aim = aim
		points[0] = Vector2(_plan[0], _plan[1])
		table.sync(points, false, state.pockets)
		power = _plan[4]
		called = int(_plan[7])
		_think = 1.1
	preview()


func _target(id: int) -> bool:
	if training():
		return true
	match int(state.target):
		1: return id < 8
		2: return id > 8
		8: return id == 8
	return id != 8


func _score() -> void:
	if training():
		set_counter(int(state.shots), "POOL_SHOTS")
		return
	var score := [0,0]
	for side in 2:
		var group := int(state.groups[side])
		if group == 0:
			continue
		for i in range(1,8):
			if points[i + 8 * (group - 1)].x > 2:
				score[side] += 1
	if cup != null and cup.watching():
		set_duel_score(score[0], score[1], _who(1), _who(2))
		set_active_side(state.turn == 1)
	elif net_active():
		set_duel_score(score[net_side()-1], score[2-net_side()], "SCORE_YOU", net_opponent_name())
		set_active_side(state.turn == net_side())
	elif computer():
		set_duel_score(score[0], score[1], "SCORE_YOU", hud.seat.title)
		set_active_side(state.turn == 1)
	else:
		set_duel_score(score[0], score[1], "SCORE_PLAYER_1", "SCORE_PLAYER_2")
		set_active_side(state.turn == 1)


func net_side() -> int:
	return cup.side() if cup != null else super()


func net_opponent_name() -> String:
	if cup != null and not cup.watching():
		return net_name(cup.seat_for(3 - cup.side()))
	return super()


func _who(side: int) -> String:
	if cup != null:
		return tr("POOL_YOU") if side == cup.side() else net_name(cup.seat_for(side))
	if net_active():
		return tr("POOL_YOU") if side == net_side() else net_opponent_name()
	if mode == "POOL_LOCAL":
		return tr("POOL_PLAYER") % side
	return tr("POOL_YOU") if side == 1 else hud.seat.title


# Apenas partidas completas contra a máquina ou em rede. No mesmo
# aparelho não há como atribuir o resultado a um perfil individual.
func _career(won: bool, title: bool, best: int) -> String:
	if PlayerProfile.server_owned or _result_reported or (not net_active() and not computer()):
		return ""
	var locked_before: Array[int] = []
	for i in range(3, Table.CUES.size()):
		if not unlocked(i):
			locked_before.append(i)
	PlayerProfile.increment_stat(RECORDS[0])
	if won:
		PlayerProfile.increment_stat(RECORDS[1])
		if title:
			PlayerProfile.increment_stat(RECORDS[3])
	PlayerProfile.record_max(RECORDS[2], best)
	var rewards := PackedStringArray()
	for i in locked_before:
		if unlocked(i):
			rewards.append(tr(Table.CUES[i]))
	return "" if rewards.is_empty() else "\n" + tr("POOL_EARNED") % " · ".join(rewards)


func _finish() -> void:
	var side := net_side() if net_active() else 1
	var won: bool = state.winner == side
	var personal := won and (net_active() or computer())
	var message := tr("POOL_SELF_WIN") if personal else tr("POOL_WON") % _who(int(state.winner))
	if state.foul:
		message += " · " + tr(state.foul)
	var reward := _career(won, mode == "POOL_CUP" and stage == 2, int(state.best[side - 1]))
	if mode == "POOL_CUP":
		if won and stage < 2:
			stage += 1
			message = tr("POOL_NEXT")
		else:
			stage = 0
			if won:
				message = tr("POOL_CHAMP")
	hud.seat.winner = not won
	var kind := "online" if net_active() else "solo" if computer() else "pass_play"
	finish_game(message + reward, won, {"mode":kind, "shots":int(state.shots)})


func _status() -> String:
	var who := _who(int(state.turn))
	if cup != null:
		if cup.pending:
			return tr("POOL_SENDING")
		if cup.watching():
			var tag := tr("POOL_WATCHING" if cup.eliminated() else "POOL_WAIT")
			return tag + "  ·  " + tr(ROUNDS[cup.stage()]) + "  ·  " + who
	if _replay >= 0:
		return tr("POOL_REPLAY")
	if busy():
		return tr("POOL_PLAYING") % who
	if _gesture == "pull" and not needs_call():
		return tr("POOL_RELEASE" if power >= MIN_PULL else "POOL_MORE") % roundi(power * 100)
	if table.zoomed:
		return tr("POOL_ZOOM")
	if training():
		return tr(mode) + "  ·  " + tr("POOL_HAND")
	var action := tr("POOL_OPEN")
	match int(state.target):
		1: action = tr("POOL_SOLID") + "  1–7"
		2: action = tr("POOL_STRIPE") + "  9–15"
		8: action = tr("POOL_CALL" if needs_call() else "POOL_EIGHT")
	if state.shots == 0:
		action = tr("POOL_BREAK") if can_control() else tr("POOL_OPEN")
	if state.hand:
		action = tr(state.foul) + "  ·  " + (tr("POOL_HAND") if can_control() and not needs_call() else action)
	var prefix := ""
	if cup != null:
		prefix = tr(ROUNDS[cup.stage()]) + "  ·  "
	elif mode == "POOL_CUP":
		prefix = tr(ROUNDS[stage]) + "  ·  "
	elif computer() and state.shots == 0:
		prefix = tr("POOL_LEVEL") % level + "  ·  "
	return prefix + who + "  ·  " + action


func busy() -> bool:
	return _moving or _delay > 0 or _replay >= 0


func net_busy() -> bool:
	return busy()


func net_waiting_me() -> bool:
	if cup != null and (cup.pending or cup.watching()):
		return false
	return net_active() and not game_over and not busy() and state.get("turn", 0) == net_side()


func can_control() -> bool:
	if game_over or busy() or hud.showing() or rules_panel.is_open() or (is_instance_valid(_restart_dialog) and _restart_dialog.visible):
		return false
	if net_active():
		return net_waiting_me()
	return not computer() or state.turn == 1


func needs_call() -> bool:
	return not training() and state.target == 8 and called < 0


func preview() -> void:
	if points.is_empty() or busy():
		return
	if not game_over:
		set_status(_status())
	table.stick.visible = not game_over and (can_control() or _think > 0)
	if table.stick.visible:
		table.aim(points[0], aim, _cue_distance())
	hud.refresh(can_control())


func _cue_distance() -> float:
	if _gesture == "pull":
		return lerpf(_old_power * 0.26, 1.0, power)
	return power * 0.26


func _on_rules_closed(automatic: bool) -> void:
	super(automatic)
	preview()


func adjust(radians: float) -> void:
	if can_control():
		aim = aim.rotated(radians).normalized()
		preview()


func shot_command() -> PackedFloat64Array:
	var p := points[0]
	return PackedFloat64Array([p.x, p.y, aim.x, aim.y, power, english.x, english.y, called])


func shoot() -> void:
	if not can_control() or needs_call():
		return
	var command := shot_command()
	if cup != null:
		# O remetente também espera o eco do servidor. Se uma desistência
		# disputar a vez com a tacada, todos veem a mesma ordem.
		NetworkManager.send_ordered(cup.packet(command, int(state.shots)))
		preview()
		return
	if net_server():
		net_send({"shot": Array(command), "turn": int(state.shots)})
		return
	if _strike(command) and net_active():
		net_send({"shot":Array(command), "turn":int(state.shots)})


func _on_net_move(payload: Dictionary) -> void:
	if not net_active() or game_over or busy():
		return
	var data = payload.get("shot")
	if not data is Array or data.size() != 8:
		return
	for value in data:
		if not (value is int or value is float):
			return
	var sender := NetworkManager.move_sender
	if net_server():
		if cup != null and payload.table != cup.featured:
			net_departed(0)
			return
		if cup != null:
			cup.pending = false
		if not _strike(PackedFloat64Array(data)):
			_settled()
		return
	if cup == null:
		if sender != net_seat() and state.turn != net_side() and payload.get("turn") == state.shots:
			_strike(PackedFloat64Array(data))
		return
	var index = payload.get("table")
	var turn = payload.get("turn")
	if not (index is int or index is float) or not (turn is int or turn is float):
		return
	if not is_finite(index) or not is_finite(turn) or index != int(index) or turn != int(turn):
		return
	if not cup.accepts(int(index), sender, int(turn)):
		return
	if index == cup.featured:
		if sender == net_seat():
			cup.pending = false
		if not _strike(PackedFloat64Array(data)):
			preview()
	else:
		cup.other_table(int(index), PackedFloat64Array(data))
		_update_cup()


func _on_net_player_left(seat: int) -> void:
	if not net_server() and cup != null and not game_over:
		cup.withdraw(seat)
		_update_cup()


func net_denied() -> void:
	if cup != null:
		cup.pending = false
	preview()


func net_departed(_seat: int) -> void:
	if cup != null and not game_over:
		cup.project(NetworkManager.server_view, net_seat())
		_update_cup()


func _load_position() -> void:
	var snapshot: Dictionary = NetworkManager.server_view.tables[0][1]
	engine.load_table(JSON.stringify(snapshot, "", false, true))


func _settled() -> void:
	if net_server():
		if cup != null:
			cup.project(NetworkManager.server_view, net_seat())
			if cup.champion != 0 or engine != cup.boards[cup.featured]:
				_update_cup()
				return
		else:
			_load_position()
	_sync_turn()


func watch_table(index: int) -> void:
	if cup != null and not busy() and cup.watch(index):
		hud.close()
		_update_cup()


func _update_cup() -> void:
	if cup.champion != 0:
		hud.close()
		engine = cup.boards[cup.featured]
		points = engine.positions()
		state = JSON.parse_string(engine.state())
		table.sync(points, false, state.pockets)
		_score()
		var won := cup.champion == net_seat()
		var title := tr("POOL_CROWN") % net_name(cup.champion) if cup.champion > 0 else tr("POOL_NO_PLAYERS")
		if cup.champion > 0:
			title += _career(won, true, cup.best_run())
		finish_game(title, won, {"mode": "online", "cup": true, "players": net_seats()})
		preview()
		return
	if engine != cup.boards[cup.featured]:
		cancel_input()
		hud.close()
		table.reset_zoom()
		engine = cup.boards[cup.featured]
		recording.clear()
		power = 0.88
		aim = Vector2.RIGHT
		_sync_turn()
	else:
		hud.refresh_draw()
		preview()


func _strike(command: PackedFloat64Array) -> bool:
	if busy() or not engine.strike(command):
		return false
	_release_pull = _cue_distance() if _gesture == "pull" else 0.0
	_finger = FREE
	_gesture = ""
	hud.stop_fine()
	table.reset_zoom()
	_last_command = command
	points = engine.positions()
	aim = Vector2(command[2], command[3])
	power = command[4]
	called = int(command[7])
	_think = 0
	_delay = 0.07 if Quality3D.reduced_motion() or _release_pull > 0.0 else 0.24
	_ticks = 0
	_record_tick = 0
	recording.clear()
	recording.append(points)
	table.sync(points, false, state.pockets)
	table.stick.show()
	hud.refresh(false)
	set_status(_status())
	return true


func _process(delta: float) -> void:
	if game_over or (not net_active() and (hud.showing() or rules_panel.is_open() or (is_instance_valid(_restart_dialog) and _restart_dialog.visible))):
		return
	if _think > 0:
		_think = maxf(0.0, _think - delta)
		var goal := Vector2(_plan[2], _plan[3])
		var t := 1.0 if Quality3D.reduced_motion() else smoothstep(0.0, 0.85, 1.1 - _think)
		aim = _start_aim.rotated(_start_aim.angle_to(goal) * t)
		table.aim(points[0], aim, power * 0.26)
		if _think == 0.0:
			_strike(_plan)
		return
	if _replay >= 0:
		_replay += delta * 25.0
		if int(_replay) >= recording.size():
			_replay = -1
			_sync_turn()
		else:
			points = recording[int(_replay)]
			table.sync(points, true, state.pockets)
			hud.queue_redraw()
		return
	if _delay > 0:
		_delay -= delta
		# Quem puxou o taco já armou a tacada. A soltura só faz o avanço.
		var distance := power * sin(PI * clampf(_delay / 0.24, 0, 1))
		if _release_pull > 0.0:
			distance = _release_pull * clampf(_delay / 0.07, 0, 1)
		table.aim(points[0], aim, distance)
		if _delay <= 0:
			sounds.play(3, power)
			table.stick.hide()
			_moving = true
		return
	if not _moving:
		return
	_ticks += minf(delta, 0.15) * 360.0
	var count := int(_ticks)
	if count == 0:
		return
	_ticks -= count
	_moving = engine.advance(count)
	var hit: Vector3 = engine.impacts()
	for i in 3:
		sounds.play(i, hit[i])
	points = engine.positions()
	table.sync(points, true, state.pockets)
	hud.queue_redraw()
	_record_tick += count
	if _record_tick >= 12 or not _moving:
		recording.append(points)
		_record_tick %= 12
	if computer() and hit.z > 0:
		hud.seat.react(1 if state.turn == 2 else -1)
	if not _moving:
		_settled()


func undo() -> void:
	if training() and not busy() and engine.undo():
		recording.clear()
		_sync_turn()
		# Repetir no treino deve restaurar inclusive a preparação da tacada.
		points[0] = Vector2(_last_command[0], _last_command[1])
		aim = Vector2(_last_command[2], _last_command[3])
		power = _last_command[4]
		english = Vector2(_last_command[5], _last_command[6])
		table.sync(points, false, state.pockets)
		preview()


func replay() -> void:
	if busy() or net_active() or recording.size() < 2 or game_over:
		return
	_replay = 0
	_think = 0
	table.stick.hide()
	hud.refresh(false)
	set_status(_status())


func voltar_do_aparelho() -> bool:
	if hud.showing():
		hud.close()
		return true
	return super()


func cancel_input() -> void:
	if _gesture in ["aim", "rotate", "pull"]:
		aim = _grab_aim
		power = _old_power
	if _gesture == "place":
		points[0] = _before
		table.sync(points, false, state.pockets)
	_finger = FREE
	_gesture = ""
	hud.stop_fine()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT] and is_node_ready():
		cancel_input()
		preview()


func _input(event: InputEvent) -> void:
	if not is_node_ready() or game_over or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if not can_control():
		if _finger != FREE:
			cancel_input()
		return
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT: adjust(-0.002)
			KEY_RIGHT: adjust(0.002)
			KEY_UP, KEY_DOWN:
				power = clampf(power + (0.02 if event.keycode == KEY_UP else -0.02), 0.035, 1)
				preview()
			KEY_SPACE:
				if not event.echo:
					shoot()
			_: return
		get_viewport().set_input_as_handled()
		return
	var mouse := event is InputEventMouseButton or event is InputEventMouseMotion
	if not mouse and not event is InputEventScreenTouch and not event is InputEventScreenDrag:
		return
	var finger: int = -1 if mouse else event.index
	var screen: Vector2 = event.position
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		if _finger != finger:
			return
		_move(screen)
	elif event.pressed:
		if _finger != FREE or not _on_table(screen):
			return
		_press(screen, finger, event.double_click if mouse else event.double_tap)
	elif _finger == finger:
		if event.canceled:
			cancel_input()
			preview()
		else:
			_move(screen)
			if _gesture == "zoom":
				table.toggle_zoom(table.project(_origin))
			elif _gesture == "pull":
				if power >= MIN_PULL:
					shoot()
				else:
					power = _old_power
			_finger = FREE
			_gesture = ""
			preview()
	else:
		return
	get_viewport().set_input_as_handled()


func _on_table(screen: Vector2) -> bool:
	if table.field.has_point(screen):
		return true
	# O taco e o pano ampliado podem ultrapassar a moldura original.
	if not table.stick.visible or not hud.get_global_rect().has_point(screen):
		return false
	for control: Control in [top_bar, hud.status, hud.menu, hud.spin, hud.meter, hud.left, hud.right, hud.shoot, hud.seat]:
		if control.visible and control.get_global_rect().has_point(screen):
			return false
	var p := table.pick(screen)
	if table.zoomed and Rect2(-Table.SIZE * 0.5, Table.SIZE).has_point(p):
		return true
	var tip := Vector2(table.stick.position.x, table.stick.position.z)
	var offset := p - tip
	return offset.dot(aim) <= 0 and offset.dot(aim) >= -table.cue_length and absf(offset.cross(aim)) * table.px < 32


func _press(screen: Vector2, finger: int, double_tap: bool) -> void:
	if not double_tap and state.target == 8 and not training():
		for i in 6:
			var hole: Array = state.pockets[i]
			if screen.distance_to(table.project(table.pocket_center(hole))) < maxf(44, table.px * 0.09):
				called = i
				preview()
				return
	_finger = finger
	_origin = table.pick(screen)
	_before = points[0]
	_old_power = power
	_grab_aim = aim
	# O Android sinaliza o toque duplo ao encostar, antes de saber se
	# o segundo toque vai virar um arrasto. Só ampliar ao soltar.
	_gesture = "zoom" if double_tap else _drag_kind()
	if _gesture == "aim":
		_move(screen)


func _drag_kind() -> String:
	var offset := _origin - _before
	# A tolerância da haste só vale atrás da branca. O pano à frente
	# serve para apontar, inclusive quando o alvo está perto da bola.
	if offset.length() * table.px <= maxf(BALL_GRIP, table.radius * table.px * 1.35):
		return "place" if state.hand or training() else "grab"
	if offset.dot(_grab_aim) < 0 and absf(offset.cross(_grab_aim)) * table.px < 32:
		return "grab"
	return "aim"


func _move(screen: Vector2) -> void:
	var p := table.pick(screen)
	if _gesture == "zoom":
		if p.distance_to(_origin) * table.px < TAP_SLOP:
			return
		_gesture = _drag_kind()
	match _gesture:
		"grab", "rotate", "pull":
			var delta := p - _origin
			if _gesture == "grab" and delta.length() * table.px < 5.0:
				return
			# Ângulo e distância são independentes em cada amostra. Conservar
			# o desvio da pega evita que o taco salte para o centro do dedo.
			var arm := _origin - _before
			if arm.length() * table.px < BALL_GRIP:
				arm = -_grab_aim * (56.0 / table.px)
			var moved := arm + delta
			if moved.length() * table.px > 6:
				var angle := arm.angle_to(moved)
				aim = _grab_aim if is_zero_approx(angle) else _grab_aim.rotated(angle)
			var extension := moved.length() - arm.length()
			if extension * table.px > 3.0:
				_gesture = "pull"
				power = clampf(extension / FULL_PULL, 0.0, 1.0)
			else:
				_gesture = "rotate"
				power = _old_power
		"place":
			var next := _before + p - _origin
			if engine.can_place(next):
				points[0] = next
				table.sync(points, false, state.pockets)
		"aim":
			hud.aim_contact = screen
			if p.distance_to(points[0]) > table.radius:
				aim = points[0].direction_to(p)
	preview()
