extends Node

signal lobby_updated(players: Dictionary)
signal connection_status_changed(text: String, connected: bool)
signal connection_failed
signal server_disconnected
signal game_starting(roster: Array)
signal all_clients_ready
signal peer_left_game(peer_id: int, character_id: String)
signal lobby_error(text: String)

enum Mode {
	PASS_AND_PLAY,
	ONLINE,
}

const DEFAULT_PORT: int = 7777
const MAX_CLIENTS: int = 5
const CHARACTER_ORDER: Array[String] = [
	"scarlet",
	"mustard",
	"white",
	"green",
	"peacock",
	"plum",
]

var mode: Mode = Mode.PASS_AND_PLAY
var peer: ENetMultiplayerPeer = null
var local_player_name: String = "Detective"
var local_character_id: String = ""

# peer_id (int) -> { "name": String, "character_id": String }
var lobby_players: Dictionary = {}
# Ordered Array of { "peer_id": int, "character_id": String, "name": String }
var locked_roster: Array = []
var ready_peers: Dictionary = {}
var game_in_progress: bool = false
var last_error: String = ""


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_online() -> bool:
	return mode == Mode.ONLINE and multiplayer.multiplayer_peer != null


func is_host() -> bool:
	if not is_online():
		return true
	return multiplayer.is_server()


func get_local_peer_id() -> int:
	if not is_online():
		return 1
	return multiplayer.get_unique_id()


func set_pass_and_play() -> void:
	disconnect_network()
	mode = Mode.PASS_AND_PLAY
	local_character_id = ""
	locked_roster.clear()
	ready_peers.clear()
	game_in_progress = false


func host_game(port: int = DEFAULT_PORT, player_name: String = "Host", bind_address: String = "") -> Error:
	disconnect_network()
	last_error = ""
	var sanitized_name: String = _sanitize_name(player_name, "Host")
	local_player_name = sanitized_name

	var enet := ENetMultiplayerPeer.new()
	if bind_address != "":
		enet.set_bind_ip(bind_address)
	var err: Error = enet.create_server(port, MAX_CLIENTS)
	if err != OK:
		last_error = "Failed to host on port %d (error %d)." % [port, err]
		lobby_error.emit(last_error)
		return err

	peer = enet
	multiplayer.multiplayer_peer = peer
	mode = Mode.ONLINE
	game_in_progress = false
	locked_roster.clear()
	ready_peers.clear()

	lobby_players.clear()
	local_character_id = CHARACTER_ORDER[0]
	lobby_players[1] = {
		"name": local_player_name,
		"character_id": local_character_id,
	}

	connection_status_changed.emit("Hosting on port %d. Waiting for players..." % port, true)
	lobby_updated.emit(lobby_players.duplicate(true))
	return OK


func join_game(address: String, port: int = DEFAULT_PORT, player_name: String = "Player") -> Error:
	disconnect_network()
	last_error = ""
	var host_addr: String = address.strip_edges()
	if host_addr == "":
		host_addr = "127.0.0.1"
	local_player_name = _sanitize_name(player_name, "Player")

	var enet := ENetMultiplayerPeer.new()
	var err: Error = enet.create_client(host_addr, port)
	if err != OK:
		last_error = "Failed to connect to %s:%d (error %d)." % [host_addr, port, err]
		lobby_error.emit(last_error)
		return err

	peer = enet
	multiplayer.multiplayer_peer = peer
	mode = Mode.ONLINE
	game_in_progress = false
	locked_roster.clear()
	ready_peers.clear()
	lobby_players.clear()
	local_character_id = ""

	connection_status_changed.emit("Connecting to %s:%d..." % [host_addr, port], false)
	return OK


func disconnect_network() -> void:
	if peer != null:
		peer.close()
		peer = null
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer = null
	mode = Mode.PASS_AND_PLAY
	lobby_players.clear()
	locked_roster.clear()
	ready_peers.clear()
	local_character_id = ""
	game_in_progress = false


func request_select_character(character_id: String) -> void:
	if not is_online():
		return
	if character_id not in CHARACTER_ORDER:
		return
	if multiplayer.is_server():
		_apply_select_character(1, character_id)
	else:
		_rpc_request_select_character.rpc_id(1, character_id)


func request_set_name(new_name: String) -> void:
	local_player_name = _sanitize_name(new_name, local_player_name)
	if not is_online():
		return
	if multiplayer.is_server():
		_apply_set_name(1, local_player_name)
	else:
		_rpc_request_set_name.rpc_id(1, local_player_name)


func host_start_game() -> bool:
	if not is_online() or not multiplayer.is_server():
		return false
	if lobby_players.size() < 2:
		lobby_error.emit("Need at least 2 players to start.")
		return false

	# Ensure every lobby player has a unique valid character.
	var used: Dictionary = {}
	for pid in lobby_players.keys():
		var cid: String = str(lobby_players[pid].get("character_id", ""))
		if cid == "" or cid not in CHARACTER_ORDER or used.has(cid):
			cid = _find_first_free_character(used)
			lobby_players[pid]["character_id"] = cid
		used[cid] = pid

	locked_roster = _build_ordered_roster()
	ready_peers.clear()
	game_in_progress = true
	_rpc_start_game.rpc(locked_roster)
	return true


func mark_game_in_progress(active: bool) -> void:
	game_in_progress = active


func notify_board_ready() -> void:
	if not is_online():
		return
	if multiplayer.is_server():
		_mark_peer_ready(1)
	else:
		_rpc_client_board_ready.rpc_id(1)


func are_all_peers_ready() -> bool:
	if not is_online():
		return true
	if locked_roster.is_empty():
		return false
	for entry in locked_roster:
		var pid: int = int(entry["peer_id"])
		if lobby_players.has(pid) and not ready_peers.has(pid):
			return false
	return true


func get_ordered_character_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry in locked_roster:
		ids.append(str(entry["character_id"]))
	return ids


func get_roster_names_map() -> Dictionary:
	var names: Dictionary = {}
	for entry in locked_roster:
		names[str(entry["character_id"])] = str(entry["name"])
	return names


func get_peer_for_character(character_id: String) -> int:
	for entry in locked_roster:
		if str(entry["character_id"]) == character_id:
			return int(entry["peer_id"])
	return 0


func get_character_for_peer(peer_id: int) -> String:
	for entry in locked_roster:
		if int(entry["peer_id"]) == peer_id:
			return str(entry["character_id"])
	if lobby_players.has(peer_id):
		return str(lobby_players[peer_id].get("character_id", ""))
	return ""


func is_peer_connected_in_lobby(peer_id: int) -> bool:
	return lobby_players.has(peer_id)


func _build_ordered_roster() -> Array:
	var roster: Array = []
	for cid in CHARACTER_ORDER:
		for pid in lobby_players.keys():
			var info: Dictionary = lobby_players[pid]
			if str(info.get("character_id", "")) == cid:
				roster.append({
					"peer_id": int(pid),
					"character_id": cid,
					"name": str(info.get("name", cid.capitalize())),
				})
				break
	return roster


func _find_first_free_character(used: Dictionary) -> String:
	for cid in CHARACTER_ORDER:
		if not used.has(cid):
			return cid
	return ""


func _get_used_characters() -> Dictionary:
	var used: Dictionary = {}
	for pid in lobby_players.keys():
		var cid: String = str(lobby_players[pid].get("character_id", ""))
		if cid != "":
			used[cid] = int(pid)
	return used


func _sanitize_name(raw_name: String, fallback: String) -> String:
	var clean: String = raw_name.strip_edges()
	if clean == "":
		clean = fallback
	return clean.left(20)


# --- Multiplayer Signals ---

func _on_peer_connected(peer_id: int) -> void:
	if not is_online() or not multiplayer.is_server():
		return
	if game_in_progress:
		if peer != null:
			peer.disconnect_peer(peer_id, false)
		return
	var cid: String = _find_first_free_character(_get_used_characters())
	if cid == "":
		if peer != null:
			peer.disconnect_peer(peer_id, false)
		return
	lobby_players[peer_id] = {
		"name": "Player %d" % peer_id,
		"character_id": cid,
	}
	_broadcast_lobby()


func _on_peer_disconnected(peer_id: int) -> void:
	if not is_online():
		return
	var cid: String = get_character_for_peer(peer_id)
	lobby_players.erase(peer_id)
	ready_peers.erase(peer_id)
	if multiplayer.is_server():
		if not game_in_progress:
			_broadcast_lobby()
		else:
			peer_left_game.emit(peer_id, cid)
	else:
		lobby_updated.emit(lobby_players.duplicate(true))


func _on_connected_to_server() -> void:
	if not is_online():
		return
	connection_status_changed.emit("Connected! Waiting for host to start...", true)
	_rpc_request_set_name.rpc_id(1, local_player_name)


func _on_connection_failed() -> void:
	last_error = "Connection failed. Check host IP and port."
	disconnect_network()
	connection_status_changed.emit(last_error, false)
	lobby_error.emit(last_error)
	connection_failed.emit()


func _on_server_disconnected() -> void:
	last_error = "Disconnected from host."
	disconnect_network()
	connection_status_changed.emit(last_error, false)
	lobby_error.emit(last_error)
	server_disconnected.emit()


# --- Lobby RPCs ---

func _broadcast_lobby() -> void:
	_rpc_sync_lobby.rpc(lobby_players)


func _apply_select_character(sender_id: int, character_id: String) -> void:
	if game_in_progress or not lobby_players.has(sender_id):
		return
	var used: Dictionary = _get_used_characters()
	if used.has(character_id) and int(used[character_id]) != sender_id:
		return
	lobby_players[sender_id]["character_id"] = character_id
	_broadcast_lobby()


func _apply_set_name(sender_id: int, new_name: String) -> void:
	if not lobby_players.has(sender_id):
		return
	lobby_players[sender_id]["name"] = _sanitize_name(new_name, "Player")
	_broadcast_lobby()


func _mark_peer_ready(sender_id: int) -> void:
	ready_peers[sender_id] = true
	if are_all_peers_ready():
		all_clients_ready.emit()


@rpc("any_peer", "reliable")
func _rpc_request_select_character(character_id: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	_apply_select_character(sender_id, character_id)


@rpc("any_peer", "reliable")
func _rpc_request_set_name(new_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	_apply_set_name(sender_id, new_name)


@rpc("authority", "call_local", "reliable")
func _rpc_sync_lobby(players_snapshot: Dictionary) -> void:
	lobby_players = players_snapshot.duplicate(true)
	var my_id: int = multiplayer.get_unique_id()
	if lobby_players.has(my_id):
		local_character_id = str(lobby_players[my_id].get("character_id", ""))
	lobby_updated.emit(lobby_players.duplicate(true))


@rpc("authority", "call_local", "reliable")
func _rpc_start_game(roster: Array) -> void:
	locked_roster = roster.duplicate(true)
	ready_peers.clear()
	game_in_progress = true
	var my_id: int = multiplayer.get_unique_id()
	for entry in locked_roster:
		if int(entry["peer_id"]) == my_id:
			local_character_id = str(entry["character_id"])
			break
	game_starting.emit(locked_roster)


@rpc("any_peer", "reliable")
func _rpc_client_board_ready() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	_mark_peer_ready(sender_id)
