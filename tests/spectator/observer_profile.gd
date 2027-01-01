extends RefCounted

## Um resultado recebido em outra tela nunca pertence ao perfil do espectador.
## A cópia profunda detecta também alterações de listas e dicionários no lugar.
static func snapshot(root: Window) -> Dictionary:
	var profile := root.get_node("PlayerProfile")
	var wallet := root.get_node("WalletService")
	var state := {"wallet": [wallet.balance(), wallet.revision()]}
	for key in ["lifetime_xp", "level", "current_streak", "longest_streak", "last_played_date",
			"stats", "per_game", "unlocked_achievements", "achievement_progress", "flags",
			"active_quests", "claimed_rewards"]:
		state[key] = profile.get(key)
	return state.duplicate(true)
