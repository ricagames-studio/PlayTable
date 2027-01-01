extends RefCounted

## O formato `view` do perfil v1 da TV: montagem e conferência.

const KEYS: Array[String] = ["family", "rows", "cols", "cells", "turn", "scores", "finished"]
const FAMILIES: Array[String] = ["grid", "track", "dice", "cards", "domino", "score"]
const MAX_SIDE := 16
const MAX_SEATS := 8
const MAX_SCORE := 99999


## Depois do fim ninguém tem a vez: `turn` vira 0.
static func make(family: String, rows: int, cols: int, cells: Array, turn: int,
		scores: Array, finished: bool) -> Dictionary:
	return {"family": family, "rows": rows, "cols": cols, "cells": cells,
		"turn": 0 if finished else turn, "scores": scores, "finished": finished}


## Cópia de uma lista de `count` inteiros entre `low` e `high`. Vazia se a
## origem não for exatamente isso, o que faz a mesa ser recusada.
static func ints(source: Variant, count: int, low: int, high: int) -> Array:
	if not (source is Array or source is PackedInt32Array) or source.size() != count:
		return []
	var copy: Array = []
	for value: Variant in source:
		if not value is int or value < low or value > high:
			return []
		copy.append(value)
	return copy


static func is_valid(view: Dictionary) -> bool:
	if view.size() != KEYS.size() or not view.has_all(KEYS):
		return false
	if not view.family is String or view.family not in FAMILIES or not view.finished is bool:
		return false
	if not (_between(view.rows, 1, MAX_SIDE) and _between(view.cols, 1, MAX_SIDE)
			and _between(view.turn, 0, MAX_SEATS)):
		return false
	if not view.cells is Array or view.cells.size() != view.rows * view.cols:
		return false
	if not view.scores is Array or not _between(view.scores.size(), 1, MAX_SEATS):
		return false
	return view.cells.all(func(v: Variant) -> bool: return _between(v, -128, 127)) \
		and view.scores.all(func(v: Variant) -> bool: return _between(v, -MAX_SCORE, MAX_SCORE))


static func _between(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high
