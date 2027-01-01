class_name JogosSpectatorReplayFile
extends RefCounted

## Escrita incremental de um replay. Cada linha é entregue ao sistema antes de
## `append_line()` devolver, para que uma queda perca no máximo a última.

var _path: String = ""
var _file: FileAccess = null
var _size: int = 0


## Nunca sobrescreve um arquivo existente.
func create(path: String) -> Error:
	if _file != null:
		return ERR_ALREADY_IN_USE
	if FileAccess.file_exists(path):
		return ERR_ALREADY_EXISTS
	var created: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if created == null:
		return FileAccess.get_open_error()
	created.close()
	# Reabrir evita o modo do editor que só troca o arquivo ao fechar.
	_file = FileAccess.open(path, FileAccess.READ_WRITE)
	if _file == null:
		var error: Error = FileAccess.get_open_error()
		DirAccess.remove_absolute(path)
		return error
	_path = path
	_size = 0
	return OK


func append_line(line: String) -> Error:
	return _append_bytes((line + "\n").to_utf8_buffer())


func size() -> int:
	return _size


func close() -> void:
	if _file != null:
		_file.close()
		_file = null


## Fecha e apaga o que este objeto criou.
func discard() -> Error:
	close()
	if _path.is_empty() or not FileAccess.file_exists(_path):
		return OK
	return DirAccess.remove_absolute(_path)


func _append_bytes(bytes: PackedByteArray) -> Error:
	if _file == null:
		return ERR_UNCONFIGURED
	_file.store_buffer(bytes)
	_file.flush()
	# Com o disco cheio, a falha pode surgir só ao descarregar o buffer, que não
	# devolve erro. O tamanho visto por outra abertura é a prova da escrita.
	var written: FileAccess = FileAccess.open(_path, FileAccess.READ)
	if written == null or written.get_length() != _size + bytes.size():
		return ERR_FILE_CANT_WRITE
	_size += bytes.size()
	return OK
