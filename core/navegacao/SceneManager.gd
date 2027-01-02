extends "res://addons/jogos_core/nav/scene_manager_autoload.gd"

## Manages scene transitions with overlay.
## Herda do SceneManager canônico de jogos_core.

const DEVICE_SHOTS := preload("res://core/debug/DeviceShots.gd")


var _cover: CenterContainer
var _window_mode := Window.MODE_WINDOWED
var _scene_scripts: Array[Script] = []


func _ready() -> void:
	super._ready()
	if loader.uses_threaded_loading():
		scene_changing.connect(_prepare_scripts)
		scene_changed.connect(_release_scripts)
		scene_failed.connect(_release_scripts)
	if OS.has_feature("mobile"):
		scene_changing.connect(_show_cover)
		scene_changed.connect(_hide_cover)
		scene_failed.connect(_hide_cover)
	if DEVICE_SHOTS.pedido():
		add_child.call_deferred(DEVICE_SHOTS.new())


# No Godot 4.7.2, a primeira compilação de scripts na thread de carga deixa
# referências vivas ao sair. Compile na thread principal e mantenha os scripts
# até a troca. A cena e seus demais recursos continuam com a carga em paralelo.
func _prepare_scripts(path: String) -> void:
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	for dependency in ResourceLoader.get_dependencies(path):
		var source := dependency.rsplit("::", true, 1)[-1]
		if source.ends_with(".gd"):
			var script := load(source) as Script
			if script != null:
				_scene_scripts.append(script)


func _release_scripts(_path: String, _error := OK) -> void:
	_scene_scripts.clear()


# O carregador móvel é síncrono. A capa já exibida no catálogo fica
# visível durante a carga, inclusive quando a sala abre a mesa.
func _show_cover(path: String) -> void:
	if path != "res://games/sinuca/PoolGame.tscn":
		return
	_cover = CenterContainer.new()
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.veil.add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := UIKit.vbox(22)
	_cover.add_child(card)
	var title := UIKit.rotulo(tr("GAME_POOL"), 48, Color("f8c467"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(title)
	var art := TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(560, 315)
	art.texture = load("res://games/sinuca/intro.jpg")
	card.add_child(art)
	var loading := UIKit.rotulo(tr("POOL_LOADING"), 30, Color("fff0da"))
	loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(loading)


func _hide_cover(_path: String, error := OK) -> void:
	if not is_instance_valid(_cover):
		return
	var closing := _cover
	_cover = null
	# A troca de cena antecede o primeiro quadro 3D. Enquanto o driver
	# prepara os materiais, mantenha a capa no último quadro apresentado.
	if error == OK and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
	closing.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.keycode == KEY_F11 and event.pressed and not event.echo):
		return
	if not OS.has_feature("pc"):
		return
	var window := get_window()
	if window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
		window.mode = _window_mode
	else:
		_window_mode = window.mode
		window.mode = Window.MODE_FULLSCREEN
	get_viewport().set_input_as_handled()
