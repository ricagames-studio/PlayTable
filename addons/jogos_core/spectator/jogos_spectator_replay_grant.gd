class_name JogosSpectatorReplayGrant
extends RefCounted

## Autorização específica de um replay, separada da permissão de transmitir.
##
## Vale para um único id e nega por padrão: gravar, recortar e publicar são
## escopos distintos. O mesmo objeto acompanha gravador e arquivo aberto, então
## `revoke()` vale na hora para ambos.
##
## Os escopos gravados no arquivo declaram o que foi consentido, mas um arquivo
## local pode ser editado. Quem publica deve conferir o id com a autoridade.

const FormatScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")

var _id: String
var _game: String
var _scopes: Array[String]
var _expires: int
var _revoked: bool = false


## `expires_unix` em segundos; 0 = sem prazo.
func _init(
		replay_id: String, game_key: String, granted: Array[String],
		expires_unix: int = 0) -> void:
	_id = replay_id
	_game = game_key
	_scopes = granted.duplicate()
	_expires = expires_unix


func is_valid() -> bool:
	return FormatScript.is_id(_id) and FormatScript.is_game(_game) \
			and FormatScript.are_scopes(_scopes) \
			and _expires >= 0 and _expires <= FormatScript.MAX_EXPIRES


func is_expired(now_unix: int) -> bool:
	return _expires > 0 and now_unix >= _expires


func is_revoked() -> bool:
	return _revoked


func allows(scope: String, now_unix: int) -> bool:
	return is_valid() and not _revoked and not is_expired(now_unix) and _scopes.has(scope)


## Replay que não pode ser publicado também não gera recorte.
func allows_clip(now_unix: int) -> bool:
	return allows(FormatScript.SCOPE_CLIP, now_unix) \
			and allows(FormatScript.SCOPE_PUBLISH, now_unix)


## Irreversível neste objeto. Não apaga arquivos; ver `JogosSpectatorReplayStore`.
func revoke() -> void:
	_revoked = true


func id() -> String:
	return _id


func game() -> String:
	return _game


func scopes() -> Array[String]:
	return _scopes.duplicate()


func expires() -> int:
	return _expires
