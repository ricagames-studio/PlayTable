extends CanvasLayer

## O painel da TV local no aparelho de quem joga. Quem abriu a sala liga a porta,
## gera o código e confirma ou retira telas; todos autorizam ou retiram a própria
## autorização por aqui.
##
## Precisa sobreviver à troca de cena: um só, filho da raiz. Fechar o painel o
## esconde e não encerra a transmissão. É o único arquivo da TV local que
## conversa com o `NetworkManager`; os campos com `_` são só lidos.

const Broadcast := preload("res://core/spectator/TVLocalBroadcast.gd")
const Text := preload("res://core/spectator/TVLocalText.gd")
const Wire := preload("res://core/spectator/TVLocalWire.gd")
const LanHub := preload("res://core/net/LanHub.gd")

const LAYER := 96
const WIDTH := 640.0

## Trocável pela suíte.
var network: Node = null
var broadcast := Broadcast.new()

var _hub: LanHub = null
var _round := 0
var _failed := false
var _drawn: Array = []
var _code_label: Label = null
var _box := VBoxContainer.new()


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	if network == null:
		network = get_node_or_null("/root/NetworkManager")
	_build()


func _exit_tree() -> void:
	broadcast.close()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		broadcast.refresh()


## Roda depois do `NetworkManager`, que já leu a sala neste quadro.
func _process(_delta: float) -> void:
	if network == null:
		return
	if broadcast.is_open():
		_follow_match()
	broadcast.poll()
	if visible:
		_refresh()


# ------------------------------------------------------------------ comandos

func turn_on(address: String) -> bool:
	var hub := _current_hub()
	_failed = hub == null or not bool(network.call(&"is_active")) or not broadcast.open(hub, address)
	if _failed:
		return false
	_hub = hub
	_round = int(network.get(&"round_number"))
	broadcast.server.issue_code()
	return true


func turn_off() -> void:
	broadcast.close()
	_hub = null


## A escolha da pessoa deste aparelho, nunca listada em lugar nenhum.
func allow() -> void:
	network.call(&"set_tv_consent", true, false)


func withdraw() -> void:
	network.call(&"set_tv_consent", false)


func _current_hub() -> LanHub:
	return network.get(&"_hub") as LanHub if network != null else null


func _follow_match() -> void:
	if _current_hub() != _hub:
		turn_off()
		return
	var number := int(network.get(&"round_number"))
	if number != _round:
		_round = number
		broadcast.new_match()
	var state: Variant = network.get(&"_tv_state")
	if state is Dictionary:
		broadcast.publish(state)


# -------------------------------------------------------------------- painel

func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)
	_box.custom_minimum_size.x = WIDTH
	_box.add_theme_constant_override("separation", 12)
	margin.add_child(_box)


## Só remonta quando algo mudou: refazer a cada quadro engoliria o toque.
func _refresh() -> void:
	var server := broadcast.server
	var offered := bool(network.call(&"tv_supported")) and int(network.get(&"transport")) == 0
	var now := [bool(network.call(&"is_active")), _current_hub() != null, broadcast.is_open(), offered,
		str(network.get(&"tv_status")), server.status, server.code(), server.screens(),
		broadcast.network_lost(), _failed, _hub.tv_agreed() if _hub != null else 0,
		TranslationServer.get_locale()]
	if now != _drawn:
		_drawn = now
		_draw_panel(offered)
	if is_instance_valid(_code_label):
		_code_label.text = Text.of("code_value") % [Wire.show_code(server.code()), ceili(server.code_left_ms() / 1000.0)]


func _draw_panel(offered: bool) -> void:
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_code_label = null
	_line(Text.of("title"), 30)
	var hosting := _current_hub() != null
	if not bool(network.call(&"is_active")) or (hosting and Broadcast.schema_for(_current_hub().game) == null):
		_line(Text.of("unavailable"))
	elif not hosting and not offered:
		_line(Text.of("ask_host"))
	else:
		_line(Text.of("about"))
		if hosting:
			_draw_host()
		if offered:
			if str(network.get(&"tv_status")) == "off":
				_button(Text.of("allow"), allow)
			else:
				_button(Text.of("withdraw"), withdraw)
	_button(Text.of("close"), hide)


func _draw_host() -> void:
	if not broadcast.is_open():
		if _failed:
			_line(Text.of("port_busy"))
		var addresses := Wire.local_addresses()
		if addresses.is_empty():
			_line(Text.of("no_network"))
		for address in addresses:
			_button(Text.of("turn_on") % address, turn_on.bind(address))
		return
	var server := broadcast.server
	_line(Text.of("address_lost") if broadcast.network_lost() else Text.of(server.status))
	_line("%s: %s" % [Text.of("address"), broadcast.shown_address()], 26)
	if server.code() != "":
		_code_label = _line("", 26)
	else:
		_button(Text.of("new_code"), server.issue_code)
	for screen in server.screens():
		if screen["allowed"]:
			_line(Text.of("screen" if screen["on"] else "screen_off") % screen["check"])
			_button(Text.of("remove"), server.revoke.bind(screen["id"]))
		else:
			_button(Text.of("confirm") % screen["check"], server.confirm.bind(screen["id"]))
			_button(Text.of("refuse"), server.revoke.bind(screen["id"]))
	_line(Text.of("agreed") % [_hub.tv_agreed(), int(network.call(&"humans"))])
	_button(Text.of("turn_off"), turn_off)


func _line(text: String, font_size: int = 20) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	_box.add_child(label)
	return label


func _button(text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 56
	button.pressed.connect(action)
	_box.add_child(button)
