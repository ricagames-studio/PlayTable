extends RefCounted

## Textos das gravações locais. Ficam aqui pelo mesmo motivo de `TVControlText`:
## a TV entra e sai sem mexer nas traduções do aplicativo. Vez e resultado são
## os de `TVLocalText`.

const PT := {
	"library": "Minhas gravações",
	"library_about": "Partidas contra a IA que você escolheu gravar. Ficam neste aparelho e o jogo não as envia a ninguém.",
	"empty": "Nenhuma gravação. Durante uma partida de Quatro em Linha contra a IA, escolha gravar.",
	"watch": "Assistir",
	"delete": "Excluir",
	"back": "Voltar à lista",
	"play": "Tocar",
	"pause": "Pausar",
	"previous": "Lance anterior",
	"next": "Próximo lance",
	"seek": "Buscar lance",
	"speed": "Velocidade %s",
	"moves": "%d lances",
	"move": "Lance %d de %d",
	"until": "Guardada até %s",
	"interrupted": "Gravação interrompida",
	"interrupted_about": "A gravação parou antes do fim e vai até o último lance salvo.",
	"damaged": "Arquivo danificado. Não é possível assistir.",
	"version": "Esta gravação é de outra versão do jogo.",
	"expired": "O prazo da gravação terminou.",
	"delete_title": "Excluir gravação",
	"delete_ask": "Excluir esta gravação? Não é possível desfazer.",
	"delete_failed": "Não foi possível excluir a gravação.",
	"keep": "Manter",
	"record": "Gravar partida",
	"record_ask": "Gravar esta partida?",
	"record_about": "Guarda as posições do tabuleiro e o tempo de cada lance, a partir da posição atual. Não guarda nome, perfil nem dificuldade.",
	"record_scope": "Vale só para esta partida contra a IA. A próxima pede outra autorização. O arquivo fica neste aparelho e é apagado depois do prazo.",
	"allow": "Gravar e guardar por %d dias",
	"not_now": "Agora não",
	"recording": "Gravando esta partida",
	"recording_about": "A gravação termina com a partida, ao reiniciar ou ao sair.",
	"stop_keep": "Parar e guardar",
	"stop_delete": "Parar e excluir",
	"saved": "Partida gravada",
	"failed": "A gravação parou",
	"failed_about": "Os lances já salvos, se houver, estão na lista. A partida continua normalmente.",
	"start_failed": "Não foi possível começar a gravar.",
	"full": "O limite de %d gravações foi atingido. Exclua alguma para gravar outra.",
	"unavailable": "Disponível durante uma partida de Quatro em Linha contra a IA.",
	"over": "Esta partida já terminou. Comece outra para gravar.",
}

const EN := {
	"library": "My recordings",
	"library_about": "Matches against the AI that you chose to record. They stay on this device and the game does not send them to anyone.",
	"empty": "No recordings. During a Connect Four match against the AI, choose to record.",
	"watch": "Watch",
	"delete": "Delete",
	"back": "Back to the list",
	"play": "Play",
	"pause": "Pause",
	"previous": "Previous move",
	"next": "Next move",
	"seek": "Find a move",
	"speed": "Speed %s",
	"moves": "%d moves",
	"move": "Move %d of %d",
	"until": "Kept until %s",
	"interrupted": "Interrupted recording",
	"interrupted_about": "The recording stopped before the end and goes up to the last saved move.",
	"damaged": "Damaged file. It cannot be played.",
	"version": "This recording is from another version of the game.",
	"expired": "The recording has expired.",
	"delete_title": "Delete recording",
	"delete_ask": "Delete this recording? This cannot be undone.",
	"delete_failed": "The recording could not be deleted.",
	"keep": "Keep",
	"record": "Record match",
	"record_ask": "Record this match?",
	"record_about": "Saves the board positions and the time of each move, starting from the current position. It does not save your name, profile or difficulty.",
	"record_scope": "Covers only this match against the AI. The next one asks again. The file stays on this device and is deleted when it expires.",
	"allow": "Record and keep for %d days",
	"not_now": "Not now",
	"recording": "Recording this match",
	"recording_about": "The recording ends with the match, when you restart or when you leave.",
	"stop_keep": "Stop and keep",
	"stop_delete": "Stop and delete",
	"saved": "Match recorded",
	"failed": "The recording stopped",
	"failed_about": "Any moves already saved are in the list. The match goes on as usual.",
	"start_failed": "The recording could not start.",
	"full": "The limit of %d recordings was reached. Delete one to record another.",
	"unavailable": "Available during a Connect Four match against the AI.",
	"over": "This match is over. Start another one to record.",
}

const ES := {
	"library": "Mis grabaciones",
	"library_about": "Partidas contra la IA que elegiste grabar. Se quedan en este dispositivo y el juego no las envía a nadie.",
	"empty": "No hay grabaciones. Durante una partida de Cuatro en Línea contra la IA, elige grabar.",
	"watch": "Ver",
	"delete": "Eliminar",
	"back": "Volver a la lista",
	"play": "Reproducir",
	"pause": "Pausar",
	"previous": "Jugada anterior",
	"next": "Jugada siguiente",
	"seek": "Buscar jugada",
	"speed": "Velocidad %s",
	"moves": "%d jugadas",
	"move": "Jugada %d de %d",
	"until": "Guardada hasta %s",
	"interrupted": "Grabación interrumpida",
	"interrupted_about": "La grabación se detuvo antes del final y llega hasta la última jugada guardada.",
	"damaged": "Archivo dañado. No se puede ver.",
	"version": "Esta grabación es de otra versión del juego.",
	"expired": "El plazo de la grabación terminó.",
	"delete_title": "Eliminar grabación",
	"delete_ask": "¿Eliminar esta grabación? No se puede deshacer.",
	"delete_failed": "No se pudo eliminar la grabación.",
	"keep": "Conservar",
	"record": "Grabar partida",
	"record_ask": "¿Grabar esta partida?",
	"record_about": "Guarda las posiciones del tablero y el tiempo de cada jugada, desde la posición actual. No guarda nombre, perfil ni dificultad.",
	"record_scope": "Vale solo para esta partida contra la IA. La próxima pide otra autorización. El archivo se queda en este dispositivo y se borra al vencer el plazo.",
	"allow": "Grabar y guardar por %d días",
	"not_now": "Ahora no",
	"recording": "Grabando esta partida",
	"recording_about": "La grabación termina con la partida, al reiniciar o al salir.",
	"stop_keep": "Detener y guardar",
	"stop_delete": "Detener y eliminar",
	"saved": "Partida grabada",
	"failed": "La grabación se detuvo",
	"failed_about": "Las jugadas ya guardadas, si las hay, están en la lista. La partida sigue con normalidad.",
	"start_failed": "No se pudo empezar a grabar.",
	"full": "Se alcanzó el límite de %d grabaciones. Elimina alguna para grabar otra.",
	"unavailable": "Disponible durante una partida de Cuatro en Línea contra la IA.",
	"over": "Esta partida ya terminó. Empieza otra para grabar.",
}


static func of(key: String) -> String:
	var locale := TranslationServer.get_locale().to_lower()
	var table: Dictionary = PT if locale.begins_with("pt") else (ES if locale.begins_with("es") else EN)
	return str(table.get(key, key))


## O motivo da recusa de um arquivo, em palavras.
static func problem(reason: String) -> String:
	if reason == "grant":
		return of("expired")
	return of("version" if reason.begins_with("version_") or reason == "format" else "damaged")


## Dia e hora no fuso do aparelho.
static func date(unix: int, with_time := false) -> String:
	var bias: int = Time.get_time_zone_from_system().bias
	var at := Time.get_datetime_dict_from_unix_time(unix + bias * 60)
	var english := of("play") == str(EN.play)
	var day := "%04d-%02d-%02d" % [at.year, at.month, at.day] if english \
		else "%02d/%02d/%04d" % [at.day, at.month, at.year]
	return day + (" %02d:%02d" % [at.hour, at.minute] if with_time else "")
