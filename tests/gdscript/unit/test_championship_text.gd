extends GutTest

## Os textos dos Campeonatos: data no fuso do aparelho, contagem regressiva e o
## rótulo que cada estado do servidor vira.

const TEXT := preload("res://core/telas/ChampionshipText.gd")
## 2027-01-15 08:00:00 UTC.
const NOW := 1800000000

var _text: RefCounted
var _locale: String


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("pt_BR")
	_text = TEXT.new()
	_text.bias_override = -180


func after_each() -> void:
	TranslationServer.set_locale(_locale)


func _division(state: String, extra := {}) -> Dictionary:
	var out := {"game": "quatro_em_linha", "format": "knockout", "best_of": 3, "capacity": 16, "registered": 9,
		"waitlisted": 0, "window": "closed", "registration_opens_at": NOW - 86400, "registration_closes_at": NOW + 3600,
		"checkin_opens_at": NOW + 7200, "checkin_closes_at": NOW + 9000, "my": {"state": state}}
	out.merge(extra, true)
	return out


func test_data_e_hora_saem_no_fuso_do_aparelho() -> void:
	assert_eq(_text.day_time(NOW, NOW), "15 jan, 05:00", "UTC-3")
	assert_eq(_text.clock(NOW), "05:00")
	_text.bias_override = 0
	assert_eq(_text.day_time(NOW, NOW), "15 jan, 08:00", "UTC")
	_text.bias_override = 330
	assert_eq(_text.day_time(NOW, NOW), "15 jan, 13:30", "UTC+5:30")
	_text.bias_override = -180
	# 02:30 UTC ainda é o dia anterior em UTC-3.
	assert_eq(_text.day_time(NOW - 5 * 3600 - 1800, NOW), "14 jan, 23:30")
	assert_eq(_text.day_time(0, NOW), "A definir")


func test_o_ano_aparece_quando_nao_e_o_de_agora() -> void:
	assert_eq(_text.day_time(NOW + 365 * 86400, NOW), "15 jan 2028, 05:00")
	# 31 de dezembro às 22:00 em UTC-3 já é janeiro em UTC.
	var new_year_eve := 1798765200
	assert_eq(_text.day_time(new_year_eve, NOW), "31 dez 2026, 22:00")


func test_hoje_mostra_so_a_hora() -> void:
	assert_eq(_text.until(NOW + 1500, NOW), "05:25")
	assert_eq(_text.until(NOW + 86400, NOW), "16 jan, 05:00")
	assert_eq(_text.span(NOW, NOW + 2700, NOW), "15 jan, 05:00 – 05:45")
	assert_eq(_text.span(NOW - 86400, NOW + 2700, NOW), "14 jan, 05:00 – 15 jan, 05:45")


func test_os_meses_mudam_com_o_idioma() -> void:
	TranslationServer.set_locale("en")
	assert_eq(_text.day_time(NOW, NOW), "15 Jan, 05:00")
	TranslationServer.set_locale("es")
	assert_eq(_text.day_time(NOW, NOW), "15 ene, 05:00")
	for locale in ["pt_BR", "en", "es"]:
		TranslationServer.set_locale(locale)
		var seen := {}
		for number in range(1, 13):
			seen[_text.month(number)] = true
			assert_false(_text.month(number).begins_with("CHAMP_"), "%s mês %d" % [locale, number])
		assert_eq(seen.size(), 12, locale)


func test_contagem_regressiva() -> void:
	assert_eq(TEXT.countdown(0), "00:00:00")
	assert_eq(TEXT.countdown(59), "00:00:59")
	assert_eq(TEXT.countdown(3600 + 23 * 60 + 45), "01:23:45")
	assert_eq(TEXT.countdown(99 * 3600 + 59 * 60 + 59), "99:59:59")
	assert_eq(TEXT.countdown(-5), "00:00:00", "nunca negativo")
	assert_eq(_text.wait(NOW + 90, NOW), "00:01:30")
	assert_eq(_text.wait(NOW + 10 * 86400, NOW), "25 jan, 05:00", "longe demais para contar em horas")


func test_formato_e_vagas() -> void:
	assert_eq(_text.format_of({"format": "knockout", "best_of": 3}), "Mata-mata melhor de 3")
	assert_eq(_text.format_of({"format": "knockout", "best_of": 1}), "Mata-mata em partida única")
	assert_eq(_text.format_of({"format": "league", "best_of": 1}), "Pontos corridos")
	assert_eq(_text.format_of({"format": "league", "best_of": 3}), "Pontos corridos melhor de 3")
	assert_eq(_text.seats_of({"registered": 9, "capacity": 16}), "9 de 16")
	assert_eq(_text.seats_of({"registered": 16, "capacity": 16, "waitlisted": 2}), "16 de 16 · 2 na fila")
	assert_eq(_text.game_of({"game": "quatro_em_linha"}), GameCatalog.find_by_id("quatro_em_linha").display_name())
	assert_eq(_text.game_of({"game": "jogo_que_nao_existe"}), "jogo_que_nao_existe")


func test_rodadas_do_mata_mata_tem_nome() -> void:
	assert_eq([_text.round_name(1, 4, "knockout"), _text.round_name(2, 4, "knockout"),
		_text.round_name(3, 4, "knockout"), _text.round_name(4, 4, "knockout")],
		["Oitavas de final", "Quartas de final", "Semifinal", "Final"])
	assert_eq(_text.round_name(1, 6, "knockout"), "Rodada 1")
	assert_eq(_text.round_name(3, 3, "league"), "Rodada 3", "nos pontos corridos não há final")


func test_cada_estado_do_servidor_tem_rotulo_e_acao() -> void:
	var expected := {
		"can_register": ["Inscrever-me", "register"],
		"can_join_waitlist": ["Entrar na fila de espera", "waitlist"],
		"waitlisted": ["Na fila de espera", ""],
		"registered": ["Inscrição confirmada", ""],
		"presence_open": ["Confirmar presença", "presence"],
		"present": ["Aguardando adversário", ""],
		"awaiting_opponent": ["Aguardando adversário", ""],
		"table_ready": ["Entrar na mesa", "table"],
		"under_review": ["Em análise", ""],
		"eliminated": ["Encerrado", ""],
		"finished": ["Encerrado", ""],
		"withdrawn": ["Você desistiu", ""],
		"removed": ["Inscrição removida", ""],
		"no_show": ["Presença não confirmada", ""],
		"none": ["Inscrições encerradas", ""],
	}
	for state: String in expected:
		assert_eq(_text.label_of(_division(state)), expected[state][0], state)
		assert_eq(_text.action_of(state), expected[state][1], state)
		assert_ne(_text.caption_of(_division(state), NOW), "", "%s tem legenda" % state)
	assert_eq(_text.label_of(_division("none", {"window": "upcoming"})), "Inscrições em breve")
	assert_eq(_text.label_of(_division("estado_novo_do_servidor")), "Inscrições encerradas", "estado desconhecido não vira ação")
	assert_eq(_text.action_of("estado_novo_do_servidor"), "")


func test_as_legendas_contam_com_o_relogio_do_servidor() -> void:
	assert_eq(_text.caption_of(_division("can_register"), NOW), "Inscrições até 15 jan, 06:00")
	assert_eq(_text.caption_of(_division("none", {"window": "upcoming", "registration_opens_at": NOW + 86400}), NOW),
		"Inscrições abrem em 16 jan, 05:00")
	assert_eq(_text.caption_of(_division("waitlisted", {"my": {"state": "waitlisted", "registration": {"queue_position": 2}}}), NOW),
		"Posição 2 na fila de espera")
	var registered := _division("registered", {"my": {"state": "registered", "presence": {"opens_at": NOW + 5025, "closes_at": NOW + 9000}}})
	assert_eq(_text.caption_of(registered, NOW), "Presença abre em 01:23:45")
	assert_eq(_text.caption_of(registered, NOW + 5), "Presença abre em 01:23:40")
	assert_eq(_text.caption_of(_division("registered"), NOW), "Presença abre em 02:00:00", "sem a da inscrição vale a da divisão")
	assert_eq(_text.caption_of(_division("presence_open"), NOW), "Confirme até 07:30")
	var table := _division("table_ready", {"my": {"state": "table_ready", "next": {"scheduled_at": NOW + 60, "deadline_at": NOW + 660}}})
	assert_eq(_text.caption_of(table, NOW), "Começa em 00:01:00")
	assert_eq(_text.caption_of(table, NOW + 60), "Tolerância: 00:10:00", "no horário marcado a contagem vira a tolerância")
	assert_eq(_text.caption_of(table, NOW + 659), "Tolerância: 00:00:01")
	assert_eq(_text.caption_of(table, NOW + 900), "Tolerância: 00:00:00")
	assert_eq(_text.caption_of(_division("eliminated", {"my": {"state": "eliminated", "final_rank": 5}}), NOW), "Posição final: 5")
	assert_eq(TEXT.turning_points(table), [NOW - 86400, NOW + 3600, NOW + 7200, NOW + 9000, NOW + 60, NOW + 660] as Array[int])


func test_estados_se_distinguem_pelo_desenho_e_nao_so_pela_cor() -> void:
	var drawings := {}
	for state in ["can_register", "registered", "presence_open", "awaiting_opponent", "table_ready", "under_review", "eliminated"]:
		drawings[_text.glyph_of(state)] = state
	assert_eq(drawings.size(), 7, "cada estado do caminho feliz tem um desenho próprio")


func test_confronto_sem_resultado_diz_em_que_pe_esta() -> void:
	assert_eq(_text.pair_status({"status": "scheduled", "scheduled_at": NOW}, NOW), "15 jan, 05:00")
	assert_eq(_text.pair_status({"status": "review"}, NOW), "Em análise")
	assert_eq(_text.pair_status({"status": "official", "walkover": "a"}, NOW), "Decidido por W.O.")
	assert_eq(_text.slot_name({"kind": "bye"}), "Avanço direto")
	assert_eq(_text.slot_name({"kind": "open"}), "A definir")
	assert_eq(_text.slot_name({"kind": "player", "handle": "Torre 1234"}), "Torre 1234")
