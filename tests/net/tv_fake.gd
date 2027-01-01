extends RefCounted

## Um servidor WebSocket mínimo em loopback, para os testes da TV. Quem usa
## decide o que responder; aqui só se aceita, lê e derruba.

signal text(peer: WebSocketPeer, info: Dictionary)
signal binary(peer: WebSocketPeer, packet: PackedByteArray)

var port := 0
var peers: Array[WebSocketPeer] = []

var _tcp := TCPServer.new()


func open(first: int) -> bool:
	for candidate in range(first, first + 40):
		if _tcp.listen(candidate, "127.0.0.1") == OK:
			port = candidate
			return true
	return false


func poll() -> void:
	while _tcp.is_connection_available():
		var fresh := WebSocketPeer.new()
		if fresh.accept_stream(_tcp.take_connection()) == OK:
			peers.append(fresh)
	for peer: WebSocketPeer in peers.duplicate():
		peer.poll()
		while peer.get_available_packet_count() > 0:
			var packet := peer.get_packet()
			if peer.was_string_packet():
				var info: Variant = JSON.parse_string(packet.get_string_from_utf8())
				text.emit(peer, info if info is Dictionary else {})
			else:
				binary.emit(peer, packet)
		if peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			peers.erase(peer)


## Corta todo mundo sem despedida, como um serviço que caiu.
func drop() -> void:
	for peer in peers:
		peer.close(-1)
	peers.clear()


func close() -> void:
	drop()
	_tcp.stop()
