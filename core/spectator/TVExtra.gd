extends RefCounted

## O que o público vê da Sinuca, do 21, do Sete e Meio, da Fodinha, do Buraco, da
## Cacheta, do Pife e da Purrinha, no formato `view` da TV.
##
## As cadeiras seguem a ordem da sala, e não a de quem lê: todos os aparelhos
## chegam à mesma vista. Mão, monte, morto, nomes e frases não são copiados. Os
## nomes servem só para achar o número ao lado deles. Na dúvida a resposta é
## vazia, e também enquanto a mesa ainda anima uma jogada: o público não sabe o
## resultado antes de quem está jogando.
##
## Cartas como em `TVHidden`: (naipe - 1) * 13 + valor, de 1 a 52; -1 é carta
## fechada e 0, lugar vazio. O 53 fica para o curinga impresso, que nenhum destes
## baralhos tem: o 2 do Buraco e o curinga da Cacheta saem com a própria face.

const Hidden := preload("res://core/spectator/TVHidden.gd")

## Os jogos daqui e os campos que a cena precisa ter.
const NEEDS := {
	"sinuca": ["engine", "state"],
	"blackjack": ["stage", "player_hand", "dealer_hand", "btn_hit", "online"],
	"sete_e_meio": ["state"],
	"fodinha": ["state"],
	"buraco": ["state"],
	"cacheta": ["state"],
	"pife": ["state"],
	"purrinha": ["state"],
}

const BALLS := 16
const POOL_SPAN := 120
## Um baralho: 4 ases, 4 dois e 3 três somam 21, e a décima segunda carta estoura.
const BLACKJACK_COLS := 12
## Doze figuras e um ás somam sete, e a décima quarta carta encerra a mão.
const SEVEN_COLS := 14
const LINE := 16
const RANKS := ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]


static func project(game_id: String, table: Node) -> Dictionary:
	if not is_instance_valid(table) or not NEEDS.has(game_id) or table.get("game_id") != game_id:
		return {}
	if not table.get("game_over") is bool:
		return {}
	for property: String in NEEDS[game_id]:
		if table.get(property) == null:
			return {}
	match game_id:
		"sinuca": return _sinuca(table)
		"blackjack": return _blackjack(table)
	# Os outros vêm do `SocialMatch`. Sem o motor nativo o estado fica vazio.
	if not table.state.get("names") is Array or _animating(table) \
			or Hidden._dropped(table, table.state.get("finished" if game_id == "purrinha" else "over")):
		return {}
	match game_id:
		"sete_e_meio": return _sete_e_meio(table)
		"fodinha": return _fodinha(table)
		"buraco": return _buraco(table)
		"cacheta", "pife": return _batida(table, game_id == "cacheta")
		"purrinha": return _purrinha(table)
	return {}


## 16 × 3, uma linha por bola, com a branca na 0: x, y e 1 na mesa, ou três zeros
## para a encaçapada. x percorre o comprimento da mesa e y a largura, os dois de
## 0 a 120. As posições vêm da física: a branca que a pessoa ainda arrasta e o
## replay do treino não são a mesa. O placar são as bolas do grupo que cada lado
## derrubou, ou as tacadas no treino.
static func _sinuca(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	if not state.has_all(["turn", "groups", "shots", "practice"]):
		return {}
	var balls: PackedVector2Array = table.engine.positions()
	if balls.size() != BALLS:
		return {}
	var cells: Array = []
	for ball in balls:
		if ball.x > 2.0:
			cells.append_array([0, 0, 0])
		else:
			cells.append_array([clampi(roundi((ball.x + 1.0) * 0.5 * POOL_SPAN), 0, POOL_SPAN),
				clampi(roundi((ball.y + 0.5) * POOL_SPAN), 0, POOL_SPAN), 1])
	var scores: Array = [Hidden._whole(state.shots)]
	if not state.practice:
		scores = [0, 0]
		for side in 2:
			var group: int = Hidden._whole(state.groups[side])
			if group in [1, 2]:
				for i in range(1, 8):
					scores[side] += int(balls[i + 8 * (group - 1)].x > 2.0)
	return Hidden._seal("track", BALLS, 3, cells, 0, POOL_SPAN, Hidden._whole(state.turn), scores, table.game_over)


## Primeira linha: a banca. Depois uma linha por cadeira, todas abertas na mesa
## por regra. Da banca e da mão daqui só conta a carta que já pousou e virou. O
## placar são as somas das cadeiras. Ninguém tem a vez enquanto as cartas voam.
static func _blackjack(table: Node) -> Dictionary:
	var hands: Array = [table.player_hand]
	var me := 0
	var turn := 0 if table.btn_hit.disabled else 1
	if table.online:
		if table.match_table == null or table.table == null:
			return {}
		hands = table.match_table.hands
		me = table.table.local_index()
		turn = 0 if table._moving else table.match_table.turn + 1
	var cells := _line(_landed(table.dealer_hand, table.stage._hands[table.stage.HOUSE]), BLACKJACK_COLS)
	var scores: Array = []
	for i in hands.size():
		var cards: Array = []
		if i == me:
			cards = _landed(hands[i], table.stage._hands[table.stage.PLAYER])
		else:
			for card: Card in hands[i].get_all():
				cards.append(Hidden._code(card))
		cells.append_array(_line(cards, BLACKJACK_COLS))
		var open := cards.filter(func(code: int) -> bool: return code > 0)
		scores.append(BlackjackRules.calculate_score(open.map(
			func(code: int) -> Dictionary: return {"value": (code - 1) % 13 + 1})))
	return Hidden._seal("cards", 1 + hands.size(), BLACKJACK_COLS, cells, -1, 52, turn, scores, table.game_over)


## As cartas como estão na tela. A fechada sai como -1 sem que o valor seja lido.
static func _landed(hand: CardHand, pieces: Array) -> Array:
	if hand.size() != pieces.size():
		return [Hidden.INVALID]
	var out: Array = []
	for i in pieces.size():
		if pieces[i].age <= 0.0:
			out.append(0)
		elif not pieces[i].open or pieces[i].turn < 0.5:
			out.append(-1)
		else:
			out.append(Hidden._code(hand.get_card(i)))
	return out


## Primeira linha: a banca, com -1 na carta fechada. Depois uma linha por cadeira,
## abertas por regra. O placar são os pontos de cada cadeira; com uma pessoa só,
## o segundo número são os da banca.
static func _sete_e_meio(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	var seats: int = state.names.size()
	if state.rows.size() != seats + 1:
		return {}
	var me: int = Hidden._seat_index(table)
	var hands: Array = [state.hand]
	for i in range(1, seats):
		hands.append(state.rows[i].cards)
	var cells := _line(_faces(state.rows[0].cards), SEVEN_COLS)
	for hand: Array in _seated(hands, me):
		cells.append_array(_line(_faces(hand), SEVEN_COLS))
	var scores := _seated(_tally(state.score, state.names, " · "), me)
	if seats == 1:
		scores = _pair("^Você (\\d+) × (\\d+) Banca$", state.score)
	return Hidden._seal("cards", 1 + seats, SEVEN_COLS, cells, -1, 52, _turn(table), scores, state.over)


## A vira e a carta que cada cadeira pôs na vaza, da 1 à 4. O placar são os erros
## acumulados, e ganha quem tem menos.
static func _fodinha(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	var plays := _faces(state.rows[1].cards)
	var turned := RegEx.create_from_string("^Vira (\\S+)").search(str(state.rows[0].title))
	if state.names.size() != 4 or plays.size() > 4 or turned == null:
		return {}
	var me: int = Hidden._seat_index(table)
	var cells: Array = [_face(turned.get_string(1)), 0, 0, 0, 0]
	if not plays.is_empty():
		# Sem a vez a vaza está completa, e o título diz quem abriu.
		var leader: int = Hidden._truco_leader(state, plays.size()) if state.get("turn") == null \
			else posmod(Hidden._whole(state.turn) - plays.size(), 4)
		if leader < 0:
			return {}
		for i in plays.size():
			cells[1 + (me + leader + i) % 4] = plays[i]
	var errors := _tally(str(state.score).trim_prefix("Erros · "), state.names, " · ")
	return Hidden._seal("cards", 1, 5, cells, 0, 52, _turn(table), _seated(errors, me), state.over)


## Primeira linha: o lixo, com a carta de cima por último e no máximo as 16 mais
## novas. Depois os jogos da dupla das cadeiras 1 e 3, uma linha vazia e os da
## outra dupla. É um jogo por linha; se não couberem, dividem a linha com um 0
## entre eles. O placar são os pontos baixados e, no fim, o total de cada dupla.
static func _buraco(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	var halves := str(state.score).split("\n")
	if halves.size() != 2:
		return {}
	var odd: bool = Hidden._seat_index(table) % 2 == 1
	var duos: Array = [[], []]
	for row: Dictionary in state.rows.slice(1):
		duos[int(str(row.title).begins_with("Nós ") == odd)].append(_faces(row.cards))
	var lines: Array = []
	for pack in [false, true]:
		lines = _runs(duos[0], pack) + [[]] + _runs(duos[1], pack)
		if lines.size() < LINE:
			break
	var cells := _line(_faces(state.rows[0].cards.slice(-LINE)), LINE)
	for line: Array in lines:
		cells.append_array(_line(line, LINE))
	var laid := "• (-?\\d+) baixados • (?:morto pego|sem morto)$"
	var scores := _find(laid, halves[0]) + _find(laid, halves[1])
	if state.over:
		scores = _pair("(-?\\d+) × (-?\\d+)$", state.status)
	if odd:
		scores.reverse()
	return Hidden._seal("cards", 1 + lines.size(), LINE, cells, 0, 52, _turn(table), scores, state.over)


static func _runs(runs: Array, pack: bool) -> Array:
	var lines: Array = []
	for run: Array in runs:
		if pack and not lines.is_empty() and lines[-1].size() + 1 + run.size() <= LINE:
			lines[-1] = lines[-1] + [0] + run
		else:
			lines.append(run)
	return lines


## Cacheta 4 × 4 e Pife 4 × 3. Primeira linha: o topo do descarte na primeira casa
## e, na Cacheta, a vira na última. As outras três são os jogos da batida, vazias
## até alguém bater. O placar são os pontos; no Pife, 1 para quem bateu.
static func _batida(table: Node, cacheta: bool) -> Dictionary:
	var state: Dictionary = table.state
	var seats: int = state.names.size()
	if seats != 4 or state.rows.size() not in [1, 4] or state.rows[0].cards.size() > 1:
		return {}
	var cols := 4 if cacheta else 3
	var cells: Array = []
	for i in 4:
		cells.append_array(_line(_faces(state.rows[i].cards) if i < state.rows.size() else [], cols))
	var scores: Array = []
	if cacheta:
		var score := str(state.score)
		var end := score.rfind("\nVira ")
		if end < 0:
			return {}
		cells[cols - 1] = _face(score.substr(end + 6).get_slice(" ", 0))
		scores = _tally(score.left(end), state.names, " • ")
	else:
		for who: String in state.names:
			scores.append(int(state.rows.size() == 4 and str(state.status).begins_with(who + " bateu com ")))
		# Dois nomes iguais: a mesa aberta vale mais que um vencedor errado.
		if scores.count(1) > 1:
			scores.fill(0)
	return Hidden._seal("cards", 4, cols, cells, 0, 52, _turn(table),
		_seated(scores, Hidden._seat_index(table)), state.over)


## Uma linha por cadeira: o palpite falado e os palitos na mão, -1 até existirem.
## As mãos só são lidas depois da revelação, e a daqui nunca sai antes. O placar
## são os palitos que restam: ganha quem chega a zero.
static func _purrinha(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	var open: bool = state.revealed
	var lines: Array = []
	for i in state.names.size():
		lines.append([_number(state.guesses[i]), _number(state.hidden[i]) if open else -1])
	var me: int = Hidden._seat_index(table)
	var cells: Array = []
	for line: Array in _seated(lines, me):
		cells.append_array(line)
	return Hidden._seal("score", lines.size(), 2, cells, -1, 9, _turn(table),
		_seated(state.left.map(_number), me), state.finished)


# ---------------------------------------------------------------------- comum

## As mesas de cartas recebem a jogada inteira e a contam aos poucos.
static func _animating(table: Node) -> bool:
	var felt: Variant = table.get("_table_view")
	if not is_instance_valid(felt):
		return false
	return felt.busy() if felt.has_method("busy") else felt._busy()


## A vez na ordem da sala, ou 0 quando ninguém a tem.
static func _turn(table: Node) -> int:
	var turn: Variant = table.state.get("turn")
	if turn == null:
		return 0
	return (Hidden._seat_index(table) + Hidden._whole(turn)) % table.state.names.size() + 1


## As vistas do motor começam em quem lê. Devolve a lista a partir da cadeira 1.
static func _seated(around: Array, me: int) -> Array:
	var out: Array = []
	for i in around.size():
		out.append(around[posmod(i - me, around.size())])
	return out


## Os números de "Ana 1 · Bia 0". Cada nome é conhecido e tirado inteiro, então
## nome com número ou separador não confunde. Vazia se algo sobrar.
static func _tally(text: String, names: Array, separator: String) -> Array:
	var out: Array = []
	for i in names.size():
		var head := (separator if i else "") + str(names[i]) + " "
		if not text.begins_with(head):
			return []
		text = text.substr(head.length())
		var digits := 0
		while digits < text.length() and text[digits] in "0123456789":
			digits += 1
		if digits == 0:
			return []
		out.append(int(text.left(digits)))
		text = text.substr(digits)
	return out if text.is_empty() else []


## Os números capturados, ou vazia.
static func _find(pattern: String, text: String) -> Array:
	var found := RegEx.create_from_string(pattern).search(text)
	if found == null:
		return []
	return Array(found.strings.slice(1)).map(func(part: String) -> int: return int(part))


static func _pair(pattern: String, text: Variant) -> Array:
	return _find(pattern, str(text))


static func _number(value: Variant) -> int:
	return -1 if value == null else Hidden._whole(value)


static func _faces(cards: Array) -> Array:
	return cards.map(func(card: Dictionary) -> int: return _face(str(card.face)))


static func _face(face: String) -> int:
	if face == "?":
		return -1
	var rank := RANKS.find(face.left(-1))
	var suit: int = Hidden.SUITS.get(face.right(1), 0)
	return (suit - 1) * 13 + rank + 1 if rank >= 0 and suit > 0 else Hidden.INVALID


## Completa com lugares vazios. A linha comprida demais derruba a vista.
static func _line(cards: Array, width: int) -> Array:
	if cards.size() > width:
		return [Hidden.INVALID]
	var out := cards.duplicate()
	while out.size() < width:
		out.append(0)
	return out
