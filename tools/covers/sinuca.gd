extends "res://tools/covers/cover_recipe.gd"

func compose() -> void:
	await open("res://games/sinuca/PoolGame.tscn")
	game.hud.hide()
	game.table.stick.hide()
	game.table.rotation.y = 0.0
	var eye := Vector3(0.34, 0.275, 0.32)
	shoot_from(eye, Vector3(0.584, 0.038, 0.015), 28.0)
	# Os números do jogo ficam legíveis na capa com a câmera em perspectiva.
	for i in range(1, 16):
		var ball: MeshInstance3D = game.table.balls[i]
		var number := Label3D.new()
		number.text = str(i)
		number.font_size = 68 if i < 10 else 52
		number.pixel_size = 0.00029
		number.outline_size = 0
		number.modulate = Color("131018")
		var axis := ball.position.direction_to(eye)
		var disk := CylinderMesh.new()
		disk.top_radius = 0.013
		disk.bottom_radius = 0.013
		disk.height = 0.0005
		var white := StandardMaterial3D.new()
		white.albedo_color = Color("fff9e9")
		white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var badge := MeshInstance3D.new()
		badge.mesh = disk
		badge.material_override = white
		ball.add_child(badge)
		badge.position = axis * 0.027
		badge.basis = Basis(Quaternion(Vector3.UP, axis))
		ball.add_child(number)
		number.position = axis * 0.0275
		number.look_at(eye, Vector3.UP, true)
