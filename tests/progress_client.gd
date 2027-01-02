extends RefCounted

## Só nos pilotos de loopback. Duas instalações jogam de verdade antes
## dos ensaios de aposta, sem opção de crédito de teste nos serviços.
const Link := preload("res://core/net/RoomLink.gd")


static func prepare(tree: SceneTree) -> bool:
	var wallet = tree.root.get_node("WalletService")
	var profile = tree.root.get_node("PlayerProfile")
	var api := OS.get_environment("PLAYTABLE_API")
	var casino := OS.get_environment("PLAYTABLE_TEST_CASINO")
	if not api.begins_with("http://127.0.0.1:") or not casino.begins_with("http://127.0.0.1:"):
		return false
	var deadline := Time.get_ticks_msec() + 12000
	while not wallet.is_healthy() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	if not wallet.is_healthy() or wallet.balance() != 0 or not profile.server_owned:
		return false
	var before: int = profile.lifetime_xp
	tree.root.get_node("CloudSaveSync").apply_remote({"schema":2, "lifetime_xp":99999999})
	profile.add_xp(99999999)
	profile.increment_stat("total_wins", 99999999)
	profile.set_stat("competitive_elo", 99999999)
	profile.set_achievement_progress("ACH_FIRST_BLOOD", 1)
	if profile.get_stat("total_wins") != 0 or profile.get_stat("competitive_elo") != 0:
		return false
	if profile.achievement_progress.get("ACH_FIRST_BLOOD", 0) != 0 or profile.set_flag("perfect"):
		return false
	if tree.root.get_node("RewardSystem").claim_unique_reward("test", "streak_freeze"):
		return false
	if profile.lifetime_xp != before or tree.root.get_node("RewardSystem").grant_xp(100000, "match_win") != 0:
		return false
	var http := HTTPRequest.new()
	tree.root.add_child(http)
	http.timeout = 5
	var headers := PackedStringArray(["Content-Type: application/json",
		"Authorization: Installation " + Crypto.new().generate_random_bytes(32).hex_encode()])
	if http.request(casino + "/api/v1/casino/sync", headers, HTTPClient.METHOD_POST, '{"action":"profile"}') != OK:
		return false
	var response: Array = await http.request_completed
	http.queue_free()
	if response[1] != 200:
		return false
	var opponent: Dictionary = JSON.parse_string(response[3].get_string_from_utf8())
	var mine: String = await wallet.network.seat_pass()
	var other: String = opponent.profile.pass
	if mine.is_empty() or mine == other:
		return false
	var url := api.replace("http://", "ws://") + "/rooms/play"
	var a := Link.new()
	var b := Link.new()
	var events: Array = []
	a.message.connect(func(_from: int, event: Dictionary) -> void: events.append(event))
	a.open(url, {"op":"create", "game":"jogo_da_velha","seats":2, "name":"A", "profile":mine})
	while a.room.is_empty() and Time.get_ticks_msec() < deadline:
		a.poll(0.033)
		await tree.process_frame
	if a.room.is_empty() or not a.room.get("ranked", false):
		return false
	b.open(url, {"op":"join","code":a.room.code,"name":"B","profile":other})
	while (not a.playing() or not b.playing()) and Time.get_ticks_msec() < deadline:
		a.poll(0.033)
		b.poll(0.033)
		await tree.process_frame
	if not a.playing() or not b.playing():
		return false
	for number in range(1,4):
		var cells := [0,3,1,4,2] if number != 2 else [3,0,4,1,8,2]
		var rev := 0
		for cell in cells:
			var sender := a if (rev + number) % 2 == 1 else b
			sender.send({"r":number,"s":rev,"p":{"idx":cell}},255)
			var answer: Dictionary = await _receive(tree,a,b,events,deadline)
			rev += 1
			if answer.get("op") != "play" or answer.s != rev:
				return false
		if events.is_empty() and number < 3:
			a.send({"r":number,"s":rev,"p":{"restart":true}},255)
			var next: Dictionary = await _receive(tree,a,b,events,deadline)
			if next.get("op") != "round":
				return false
	a.leave()
	b.leave()
	while wallet.statistics().matches < 3 and Time.get_ticks_msec() < deadline:
		wallet.network.refresh_profile()
		await tree.create_timer(0.35).timeout
	if wallet.statistics().matches != 3 or wallet.balance() < 12 or profile.lifetime_xp <= before:
		return false
	if profile.verified.elo != 75 or "ACH_FIRST_BLOOD" not in profile.unlocked_achievements:
		return false
	if profile.verified.rankings.LB_ELO.rank != 1 or profile.get_stat("total_wins") != 3:
		return false
	if OS.get_environment("PLAYTABLE_CHECK_RANKING") == "1":
		var page := (load("res://core/telas/PerfilScreen.tscn") as PackedScene).instantiate()
		page.on_scene_args({"tab": "ranking"})
		tree.root.add_child(page)
		await tree.process_frame
		if page.find_child("Rank_LB_ELO", true, false) == null:
			return false
		page._selecionar_ranking("wins/jogo_da_velha")
		await tree.process_frame
		page.queue_free()
	print("VERIFIED ", wallet.balance())
	if not wallet.accept_notice():
		return false
	while not wallet.can_play() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	return wallet.can_play()


static func _receive(tree: SceneTree, a: Link, b: Link, events: Array, end: int) -> Dictionary:
	while events.is_empty() and Time.get_ticks_msec() < end:
		a.poll(0.033)
		b.poll(0.033)
		await tree.process_frame
	return events.pop_front() if not events.is_empty() else {}
