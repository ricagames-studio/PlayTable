extends "res://tests/net/pilot.gd"


func my_turn() -> bool:
	if table.rules_panel.is_open():
		table.hide_rules()
	return table.net_waiting_me()


func play() -> void:
	var command: PackedFloat64Array = table.engine.plan(9)
	table.points[0] = Vector2(command[0], command[1])
	table.aim = Vector2(command[2], command[3])
	table.power = command[4]
	table.called = int(command[7])
	table.shoot()


func describe() -> Variant:
	if table.cup != null:
		return table.cup.summary()
	var balls := []
	for p: Vector2 in table.points:
		balls.append([p.x, p.y])
	return {"balls": balls, "state": table.state}
