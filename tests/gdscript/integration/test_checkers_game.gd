extends GutTest

const DAMAS := preload("res://games/damas/CheckersGame.tscn")
const Pointer := preload("res://tests/gdscript/integration/pointer_events.gd")

var saved: Dictionary
var vp: SubViewport
var game: Node


func before_each() -> void:
	saved = SaveManager.snapshot()
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1280)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child_autofree(vp)
	game = DAMAS.instantiate()
	vp.add_child(game)
	game._on_modo_trocado(false)
	await wait_process_frames(4)


func after_each() -> void:
	SaveManager.restore(saved)


func _point(r: int, c: int) -> Vector2:
	var world: Vector3 = game.board_3d.to_global(game._cell_pos(r, c))
	return game.env_3d.camera.unproject_position(world)


func test_mesa_compartilhada_alterna_a_vista_sem_perder_selecao_ou_vez() -> void:
	var camera: Camera3D = game.env_3d.camera
	assert_eq(camera.projection, Camera3D.PROJECTION_PERSPECTIVE)
	assert_eq(game.btn_view.text, "2D")
	Pointer.tap(vp, _point(5, 0), 0)
	assert_eq(game.selected_pos, Vector2i(5, 0))
	Pointer.tap(vp, game.btn_view.get_global_rect().get_center(), 0)
	await wait_process_frames(3)
	assert_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL)
	assert_false(game.assento.visible)
	assert_eq(game.btn_view.text, "3D")
	assert_true(SaveManager.get_setting("damas_vista_2d", false))
	assert_eq(game.selected_pos, Vector2i(5, 0))
	Pointer.tap(vp, _point(4, 1), 0)
	assert_eq(game.grid_data.get_cell(4, 1), 1)
	assert_eq(game._lado(), -1)
	Pointer.drag(vp, _point(2, 7), _point(3, 6), 0)
	assert_eq(game.grid_data.get_cell(3, 6), -1)
	assert_eq(game._lado(), 1)
	Pointer.tap(vp, game.btn_view.get_global_rect().get_center(), 0)
	assert_eq(camera.projection, Camera3D.PROJECTION_PERSPECTIVE)
	assert_false(SaveManager.get_setting("damas_vista_2d", true))
	assert_eq(game.grid_data.get_cell(4, 1), 1)
	assert_eq(game.grid_data.get_cell(3, 6), -1)


func test_mudar_a_vista_entre_saltos_preserva_a_captura_obrigatoria() -> void:
	game.grid_data = Grid2D.new(8, 8, 0)
	game.grid_data.set_cell(5, 0, 1)
	game.grid_data.set_cell(4, 1, -1)
	game.grid_data.set_cell(2, 3, -1)
	game.grid_data.set_cell(0, 7, -1)
	game._sync_pieces_3d()
	Pointer.drag(vp, _point(5, 0), _point(3, 2), -1)
	assert_eq(game.continuing_capture_pos, Vector2i(3, 2))
	Pointer.tap(vp, game.btn_view.get_global_rect().get_center(), -1)
	await wait_process_frames(3)
	assert_true(game.classic_view)
	assert_eq(game.bandeja.get_child_count(), 1)
	assert_eq(game.board_3d.state_of(1, 4), Board3D.CellState.VALID)
	Pointer.tap(vp, _point(1, 4), -1)
	assert_eq(game.grid_data.get_cell(1, 4), 1)
	assert_eq(game.bandeja.get_child_count(), 2)
	assert_eq(game._lado(), -1)


func test_vista_de_cima_mantem_casas_quadradas_e_alvos_apos_girar_a_tela() -> void:
	Pointer.tap(vp, game.btn_view.get_global_rect().get_center(), 0)
	for screen in [Vector2i(720, 1280), Vector2i(1280, 720), Vector2i(720, 960)]:
		vp.size = screen
		await wait_process_frames(4)
		var width := _point(0, 0).distance_to(_point(0, 7))
		assert_almost_eq(width, _point(7, 0).distance_to(_point(7, 7)), 0.1)
		assert_almost_eq(width, _point(0, 0).distance_to(_point(7, 0)), 0.1)
		assert_true(vp.get_visible_rect().encloses(game.btn_view.get_global_rect()))
		for r in 8:
			for c in 8:
				var point := _point(r, c)
				assert_true(vp.get_visible_rect().has_point(point))
				assert_eq(game.picker.target_at(point), Vector2i(r, c))
				assert_false(game.btn_view.get_global_rect().has_point(point))
