extends GutTest

## O cartão de um jogo sem capa. O jogo é fictício para o teste continuar
## valendo quando todos os jogos do catálogo tiverem arte.

const CARD := preload("res://core/telas/GameCard.gd")


func test_jogo_sem_capa_nao_carrega_caminho_vazio_e_segue_utilizavel() -> void:
	var game := GameDefinition.create("Jogo sem capa", "", "res://games/teste_sem_capa/Nada.tscn", &"board")
	assert_eq(CARD.art_path(game), "", "o jogo fictício não tem arte")

	var taps: Array[int] = []
	var card := CARD.build_for(game, "Contexto", func() -> void: taps.append(1))
	add_child_autofree(card)
	var picture := card.find_child("Capa", true, false) as TextureRect
	assert_true(picture.is_visible_in_tree(), "a capa está visível, então seria pedida")

	# Força o _process no mesmo quadro do _ready, antes de o queue_free() valer.
	for child in card.get_children():
		if child is CARD.LateCover:
			child._process(0.0)
	assert_engine_error_count(0, "nenhum recurso de caminho vazio foi pedido")
	assert_null(picture.texture)

	await wait_process_frames(2)
	for child in card.get_children():
		assert_false(child is CARD.LateCover, "o carregador não fica no cartão")
	assert_engine_error_count(0, "nem nos quadros seguintes")

	assert_eq((card.find_child("Nome", true, false) as Label).text, "Jogo sem capa")
	assert_false(card.disabled)
	card.pressed.emit()
	assert_eq(taps.size(), 1, "o cartão continua respondendo ao toque")
