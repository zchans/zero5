extends Node

# Tells when the program that started this game is gone: it keeps a port of this machine
# open for as long as it runs, however it ends. Nobody else may be left to end the game.
signal closed

var _peer := StreamPeerTCP.new()
var _met := false

func _init(port: int) -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_peer.connect_to_host("127.0.0.1", port)

func _process(_delta: float) -> void:
	_peer.poll()
	if _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED: _met = true
	elif _met:
		set_process(false)
		closed.emit()
