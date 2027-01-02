extends "res://tests/net/pilot.gd"

## Aprende só com as cartas que viu abertas.
var _seen := {}


func my_turn() -> bool:
	if net.authoritative():
		for card: Control in table.cards:
			if card.is_face_up:
				_seen[card] = card.symbol_type
	return not table.game_over and table._minha_vez()


func play() -> void:
	var closed: Array = table.cards.filter(func(card: Control) -> bool: return not card.is_face_up)
	var card: Control = pick(closed)
	if net.authoritative():
		var unknown := closed.filter(func(c: Control) -> bool: return not _seen.has(c))
		if not unknown.is_empty():
			card = pick(unknown)
		for other: Control in closed:
			if not _seen.has(other):
				continue
			if table.first_card != null:
				if _seen[other] == table.first_card.symbol_type:
					card = other
					break
			elif closed.any(func(c: Control) -> bool: return c != other and _seen.get(c) == _seen[other]):
				card = other
				break
	if not net.authoritative() and table.first_card != null and rng.randf() < 0.5:
		card = closed.filter(func(other: Control) -> bool:
			return other.symbol_type == table.first_card.symbol_type)[0]
	card.card_clicked.emit(card)


func describe() -> Variant:
	return {"cards": table.cards.map(func(card: Control) -> Array:
			return [card.symbol_type, card.is_face_up, card.is_matched]),
		"pairs": table.pairs_by_seat, "plays": table.moves_count, "player": table.current_player}
