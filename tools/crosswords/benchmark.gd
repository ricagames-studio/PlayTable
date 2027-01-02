extends SceneTree

## Compare the two Godot/Rust refresh paths with the very same board and
## progress. No disk I/O, rendering, animation or manual gesture is timed.
const SAMPLES := 1000


func _initialize() -> void:
	var engine = ClassDB.instantiate("PlayTableCrosswords")
	var begin := Time.get_ticks_usec()
	if engine == null or not engine.start("") or not engine.has_method("hint_price"):
		push_error("Recompile a extensão do Giro antes de medir.")
		quit(1)
		return
	print("Giro · primeira carga em µs ", Time.get_ticks_usec() - begin)
	var fresh: String = engine.checkpoint()
	for stage in [[1, "MAOR"], [476, "ALSOHF"], [21000, "IOVGETRRS"]]:
		var saved := fresh.replace('"level":1,', '"level":%d,' % stage[0]).replace("MAOR", stage[1])
		if not engine.start(saved):
			quit(1)
			return
		var snapshot: String = engine.snapshot()
		var checkpoint: String = engine.checkpoint()
		var full := PackedInt64Array()
		var moves := PackedInt64Array()
		for i in SAMPLES + 20:
			begin = Time.get_ticks_usec()
			var original: Dictionary = JSON.parse_string(engine.snapshot())
			engine.checkpoint()
			var full_us := Time.get_ticks_usec() - begin
			begin = Time.get_ticks_usec()
			var progress: Dictionary = JSON.parse_string(engine.checkpoint())
			var finished: bool = progress.found.size() == original.board.words.size()
			engine.hint_price()
			var move_us := Time.get_ticks_usec() - begin
			if original.progress != progress or original.finished != finished:
				push_error("Estado inconsistente")
				quit(1)
				return
			if i >= 20:
				full.append(full_us)
				moves.append(move_us)
		full.sort()
		moves.sort()
		print("Giro · fase %d · amostras %d · bytes JSON %d → %d · mediana µs %d → %d · p95 µs %d → %d" % [
			stage[0], SAMPLES, snapshot.to_utf8_buffer().size(), checkpoint.to_utf8_buffer().size(),
			full[SAMPLES / 2], moves[SAMPLES / 2], full[SAMPLES * 95 / 100], moves[SAMPLES * 95 / 100]])
	quit()
