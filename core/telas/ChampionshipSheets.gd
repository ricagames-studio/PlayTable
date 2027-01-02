extends RefCounted

## As folhas dos Campeonatos: regulamento, inscrição, opções de TV, desistência
## e recurso. Cada uma abre por cima da tela e fecha no Voltar.

const UI := preload("res://core/telas/HubUI.gd")
const SHEET := preload("res://core/telas/HubSheet.gd")
const TEXT := preload("res://core/telas/ChampionshipText.gd")
const REASON_LIMIT := 400


# ------------------------------------------------------------- regulamento

static func regulation(screen: Control, event: Dictionary) -> void:
	var rule: Dictionary = event.get("regulation", {})
	var sheet := SHEET.new()
	sheet.name = "FolhaRegulamento"
	sheet.title = screen.tr("CHAMP_REGULATION")
	sheet.span = 900.0
	var version := UI.label(screen.tr("CHAMP_REGULATION_VERSION") % int(rule.get("version", 0)), UIKit.FONTE_MIUDA, UI.MUTED)
	version.name = "VersaoRegulamento"
	sheet.content.add_child(version)
	var body := UI.paragraph(str(rule.get("body", "")) if str(rule.get("body", "")) != ""
		else screen.tr("CHAMP_REGULATION_EMPTY"), UIKit.FONTE_CORPO, UI.TEXT)
	body.name = "TextoRegulamento"
	sheet.content.add_child(body)
	screen.attach_sheet(sheet)


# ---------------------------------------------------------------- inscrição

## Sem conta, a folha pede a ativação e para aí. Com conta, pede o aceite do
## regulamento na versão exibida e, à parte, as duas escolhas de TV.
static func registration(screen: Control, slug: String, division_id: String) -> void:
	var sheet := SHEET.new()
	sheet.name = "FolhaInscricao"
	sheet.title = screen.tr("CHAMP_REGISTRATION")
	# A conta nasce com a folha aberta: ela passa sozinha ao passo seguinte.
	var on_account := func() -> void:
		if is_instance_valid(sheet) and not sheet.is_queued_for_deletion() \
				and sheet.get_meta(&"account", false) != screen.service.has_account():
			_fill_registration(screen, sheet, slug, division_id)
	FriendsService.changed.connect(on_account)
	sheet.tree_exited.connect(func() -> void:
		if FriendsService.changed.is_connected(on_account):
			FriendsService.changed.disconnect(on_account))
	_fill_registration(screen, sheet, slug, division_id)


static func _fill_registration(screen: Control, sheet: Control, slug: String, division_id: String) -> void:
	UI.clear(sheet.content)
	UI.clear(sheet.footer)
	var service: Node = screen.service
	var event: Dictionary = service.details.get(slug, {})
	var division: Dictionary = screen.division_of(slug, division_id)
	sheet.set_meta(&"account", service.has_account())
	var note := _note()
	var cancel := UI.button(screen.tr("BTN_CANCEL"), sheet.close_sheet)
	cancel.name = "BtnCancelarInscricao"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(cancel)

	if not service.has_account():
		var ask := UI.paragraph(screen.tr("CHAMP_ACCOUNT_NEEDED"), UIKit.FONTE_CORPO, UI.TEXT)
		ask.name = "PedidoDeConta"
		sheet.content.add_child(ask)
		sheet.content.add_child(UI.paragraph(screen.tr("FRIENDS_WELCOME_DATA")))
		sheet.content.add_child(note)
		var activate := UI.button(screen.tr("CHAMP_ACTIVATE"), Callable(), UI.Look.PRIMARY)
		activate.name = "BtnAtivarConta"
		activate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		activate.size_flags_stretch_ratio = 1.6
		UI.connect_action(activate, func() -> void:
			screen.say("")
			activate.disabled = true
			var created: bool = await FriendsService.activate()
			if created:
				# Com a conta o servidor passa a mandar o estado da inscrição.
				screen.reload()
			elif is_instance_valid(activate):
				activate.disabled = false
				screen.say("CHAMP_ERR_SERVER"))
		sheet.footer.add_child(activate)
		screen.attach_sheet(sheet, activate, note)
		return

	var version := int(event.get("regulation", {}).get("version", 0))
	var waitlist := TEXT.state_of(division) == "can_join_waitlist"
	var heading := str(event.get("name", ""))
	if str(division.get("name", "")) != "":
		heading += " · " + str(division["name"])
	sheet.content.add_child(UI.paragraph(heading, UIKit.FONTE_CORPO, UI.TEXT))
	var read := UI.button(screen.tr("CHAMP_READ_REGULATION"), func() -> void: regulation(screen, event))
	read.name = "BtnLerRegulamento"
	sheet.content.add_child(read)
	var confirm := UI.button(screen.tr("CHAMP_MAIN_WAITLIST") if waitlist else screen.tr("CHAMP_MAIN_REGISTER"),
		Callable(), UI.Look.PRIMARY)
	confirm.name = "BtnConfirmarInscricao"
	confirm.disabled = true
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm.size_flags_stretch_ratio = 1.6
	var accept := toggle(screen, "ChkAceite", screen.tr("CHAMP_ACCEPT") % version, false)
	sheet.content.add_child(accept)
	var choices := _tv_choices(screen, sheet.content, false, false)
	sheet.content.add_child(note)
	accept.set_meta(&"changed", func() -> void: confirm.disabled = not is_on(accept))
	UI.connect_action(confirm, func() -> void:
		screen.say("")
		confirm.disabled = true
		var done: bool = await service.register(slug, division_id, version, choices.call()[0], choices.call()[1])
		if not is_instance_valid(sheet) or sheet.is_queued_for_deletion():
			return
		if done:
			sheet.close_sheet()
		elif service.last_error == "CHAMP_ERR_REGULATION":
			# O regulamento mudou: o aceite vale para a versão lida, então a
			# folha recomeça com a nova.
			await service.load_detail(slug)
			if is_instance_valid(sheet) and not sheet.is_queued_for_deletion():
				_fill_registration(screen, sheet, slug, division_id)
				screen.say("CHAMP_ERR_REGULATION")
		else:
			confirm.disabled = not is_on(accept))
	sheet.footer.add_child(confirm)
	screen.attach_sheet(sheet, read, note)


# ----------------------------------------------------------------------- TV

static func tv(screen: Control, slug: String, division: Dictionary) -> void:
	var mine: Dictionary = division["my"].get("registration", {})
	var sheet := SHEET.new()
	sheet.name = "FolhaTV"
	sheet.title = screen.tr("CHAMP_TV_OPTIONS")
	var choices := _tv_choices(screen, sheet.content, bool(mine.get("broadcast", false)), bool(mine.get("listed", false)))
	var note := _note()
	sheet.content.add_child(note)
	var cancel := UI.button(screen.tr("BTN_CANCEL"), sheet.close_sheet)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(cancel)
	var save := UI.button(screen.tr("CHAMP_SAVE"), Callable(), UI.Look.PRIMARY)
	save.name = "BtnSalvarTV"
	save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.connect_action(save, func() -> void:
		screen.say("")
		save.disabled = true
		var done: bool = await screen.service.set_tv(slug, division["id"], choices.call()[0], choices.call()[1])
		if not is_instance_valid(sheet) or sheet.is_queued_for_deletion():
			return
		if done:
			sheet.close_sheet()
		else:
			save.disabled = false)
	sheet.footer.add_child(save)
	screen.attach_sheet(sheet, sheet.content.find_child("ChkTransmitir", true, false), note)


## As duas escolhas de TV, desligadas até a pessoa ligar. Aparecer na lista só
## faz sentido com a transmissão permitida. Devolve quem lê `[transmitir, listar]`.
static func _tv_choices(screen: Control, host: Control, broadcast: bool, listed: bool) -> Callable:
	host.add_child(UI.section(screen.tr("CHAMP_TV_SECTION")))
	host.add_child(UI.paragraph(screen.tr("CHAMP_TV_HINT")))
	var show := toggle(screen, "ChkTransmitir", screen.tr("CHAMP_TV_BROADCAST"), broadcast)
	var list := toggle(screen, "ChkListar", screen.tr("CHAMP_TV_LISTED"), listed and broadcast)
	var follow := func() -> void:
		list.disabled = not is_on(show)
		list.modulate.a = 1.0 if is_on(show) else 0.5
		if not is_on(show):
			set_on(screen, list, false)
	show.set_meta(&"changed", follow)
	follow.call()
	host.add_child(show)
	host.add_child(list)
	return func() -> Array: return [is_on(show), is_on(show) and is_on(list)]


# --------------------------------------------------------------- desistência

static func withdraw(screen: Control, slug: String, division: Dictionary) -> void:
	var sheet := SHEET.new()
	sheet.name = "FolhaDesistir"
	sheet.title = screen.tr("CHAMP_WITHDRAW")
	sheet.content.add_child(UI.paragraph(screen.tr("CHAMP_WITHDRAW_PLAYING") if division["status"] == "playing"
		else screen.tr("CHAMP_WITHDRAW_TEXT"), UIKit.FONTE_CORPO, UI.TEXT))
	var stay := UI.button(screen.tr("BTN_CANCEL"), sheet.close_sheet)
	stay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(stay)
	var go := UI.button(screen.tr("CHAMP_WITHDRAW"), func() -> void:
		sheet.close_sheet()
		screen.run(screen.service.withdraw.bind(slug, division["id"])), UI.Look.PRIMARY)
	go.name = "BtnConfirmarDesistencia"
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(go)
	screen.attach_sheet(sheet, stay)


# ------------------------------------------------------------------ recurso

static func appeal(screen: Control, slug: String, match_id: String) -> void:
	var sheet := SHEET.new()
	sheet.name = "FolhaRecurso"
	sheet.title = screen.tr("CHAMP_APPEAL_TITLE")
	sheet.content.add_child(UI.paragraph(screen.tr("CHAMP_APPEAL_HINT"), UIKit.FONTE_CORPO, UI.TEXT))
	var send := UI.button(screen.tr("CHAMP_APPEAL_SEND"), Callable(), UI.Look.PRIMARY)
	send.name = "BtnEnviarRecurso"
	send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var reason := UI.field("MotivoRecurso", screen.tr("CHAMP_APPEAL_REASON"))
	reason.max_length = REASON_LIMIT
	sheet.content.add_child(reason)
	var note := _note()
	sheet.content.add_child(note)
	var cancel := UI.button(screen.tr("BTN_CANCEL"), sheet.close_sheet)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.footer.add_child(cancel)
	UI.connect_action(send, func() -> void:
		if reason.text.strip_edges() == "":
			screen.say("CHAMP_APPEAL_EMPTY")
			return
		screen.say("")
		send.disabled = true
		var done: bool = await screen.service.open_appeal(match_id, reason.text, slug)
		if not is_instance_valid(sheet) or sheet.is_queued_for_deletion():
			return
		if done:
			sheet.close_sheet()
			screen.say("CHAMP_APPEAL_SENT", false)
		else:
			# O motivo digitado fica: a pessoa tenta de novo sem reescrever.
			send.disabled = false)
	sheet.footer.add_child(send)
	screen.attach_sheet(sheet, reason, note)


# -------------------------------------------------------------------- peças

static func _note() -> Label:
	var out := UI.paragraph("", UIKit.FONTE_CORPO, TableStyle.RED)
	out.name = "AvisoFolha"
	out.visible = false
	return out


## Caixa de marcar. Ligada mostra o visto, e o leitor de tela diz o estado: a
## cor não é o único sinal.
static func toggle(screen: Control, id: String, words: String, on: bool) -> Button:
	var host := UI.pressable(Callable(), 16, UI.RAISED)
	host.name = id
	host.set_meta(&"on", on)
	host.set_meta(&"words", words)
	var row := UIKit.hbox(16)
	var box := Control.new()
	box.name = "Caixa"
	box.custom_minimum_size = Vector2(44, 44)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.draw.connect(func() -> void:
		var area := Rect2(Vector2.ZERO, box.size)
		var marked: bool = host.get_meta(&"on")
		box.draw_style_box(UI.ring(UI.box(UI.BACK, 10), UI.ACCENT if marked else UI.MUTED), area)
		if marked:
			TableGlyph.draw(box, TableGlyph.Kind.CHECK, area.grow(-8.0), UI.ACCENT))
	row.add_child(box)
	row.add_child(UI.paragraph(words, UIKit.FONTE_CORPO, UI.TEXT))
	UI.fill(host, row, "")
	_speak(screen, host)
	UI.connect_action(host, func() -> void:
		set_on(screen, host, not is_on(host))
		if host.has_meta(&"changed"):
			(host.get_meta(&"changed") as Callable).call())
	return host


static func is_on(host: Button) -> bool:
	return bool(host.get_meta(&"on", false))


static func set_on(screen: Control, host: Button, on: bool) -> void:
	host.set_meta(&"on", on)
	host.find_child("Caixa", true, false).queue_redraw()
	_speak(screen, host)


static func _speak(screen: Control, host: Button) -> void:
	host.accessibility_name = "%s: %s" % [host.get_meta(&"words"),
		screen.tr("CHAMP_ON") if is_on(host) else screen.tr("CHAMP_OFF")]
