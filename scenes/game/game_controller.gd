extends Node

enum Phase {
	SETUP,
	TURN_START,
	ROLL_OR_PASSAGE,
	MOVE,
	SUGGEST_OR_ACCUSE,
	DISPROVE,
	TURN_END,
	GAME_OVER,
}

signal phase_changed(new_phase: Phase, active_player)
signal turn_started(active_player, turn_number: int)
signal dice_rolled(die1: int, die2: int, total: int)
signal suggestion_made(suggester, character_id: String, weapon_id: String, room_id: String)
signal disprove_prompted(disprover, matching_cards: Array, suggestion: Dictionary)
signal disprove_waiting(disprover)
signal suggestion_disproved(disprover, card)
signal suggestion_disproved_public(disprover)
signal accusation_result(accuser, is_correct: bool, character_id: String, weapon_id: String, room_id: String)
signal player_eliminated(player)
signal game_over(winner, envelope: Dictionary)
signal status_message(text: String)

const BoardData = preload("res://scenes/board/board_data.gd")
const DeckManager = preload("res://scenes/card/deck_manager.gd")
const PlayerScene: PackedScene = preload("res://scenes/player/player_blue.tscn")

const TURN_ORDER: Array[String] = [
	"scarlet",
	"mustard",
	"white",
	"green",
	"peacock",
	"plum",
]

const CHARACTER_COLORS: Dictionary = {
	"scarlet": Color(0.95, 0.25, 0.25),
	"mustard": Color(0.95, 0.78, 0.15),
	"white": Color(0.95, 0.95, 0.95),
	"green": Color(0.22, 0.75, 0.35),
	"peacock": Color(0.25, 0.55, 0.95),
	"plum": Color(0.68, 0.32, 0.85),
}

const CHARACTER_NAMES: Dictionary = {
	"scarlet": "Miss Scarlet",
	"mustard": "Col. Mustard",
	"white": "Mrs. White",
	"green": "Mr. Green",
	"peacock": "Mrs. Peacock",
	"plum": "Prof. Plum",
}

@export_range(2, 6) var default_player_count: int = 3
@export var auto_start: bool = true

@onready var main_board = $"../main_board"
@onready var template_player = $"../player_blue"
@onready var sfx = get_parent().get_node_or_null("SFXManager")

var net = null
var phase: Phase = Phase.SETUP
var players: Array = []
var spawned_tokens: Array = []
var current_player_index: int = 0
var turn_number: int = 0
var last_roll: Vector2i = Vector2i.ZERO
var last_roll_total: int = 0

var envelope: Dictionary = {}
var all_cards: Array = []

var current_suggestion: Dictionary = {}
var disprove_queue: Array = []
var current_disprover = null
var current_disprove_matches: Array = []
var last_disprove_result: Dictionary = {}
var disconnected_players: Dictionary = {} # player_id -> true

var winner = null
var rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	net = get_node_or_null("/root/NetworkManager")
	main_board.set_controller_managed(true)
	if not main_board.destination_selected.is_connected(_on_board_destination_selected):
		main_board.destination_selected.connect(_on_board_destination_selected)

	if is_online():
		if is_host():
			net.all_clients_ready.connect(_on_all_clients_ready)
			net.peer_left_game.connect(_on_peer_left_game)
			status_message.emit("Waiting for all players to load the board...")
			net.notify_board_ready()
		else:
			status_message.emit("Connected. Waiting for host to start...")
			net.notify_board_ready()
	elif auto_start:
		setup_game.call_deferred()


func _exit_tree() -> void:
	if net == null:
		return
	if net.all_clients_ready.is_connected(_on_all_clients_ready):
		net.all_clients_ready.disconnect(_on_all_clients_ready)
	if net.peer_left_game.is_connected(_on_peer_left_game):
		net.peer_left_game.disconnect(_on_peer_left_game)


func _on_all_clients_ready() -> void:
	if not is_online() or not is_host():
		return
	var ordered_ids: Array = net.get_ordered_character_ids()
	setup_game(ordered_ids)


func _on_peer_left_game(_peer_id: int, character_id: String) -> void:
	if not is_online() or not is_host():
		return
	if character_id == "":
		return
	disconnected_players[character_id] = true
	var p = _find_player_by_id(character_id)
	var pname: String = p.display_name if p != null else character_id.capitalize()
	_broadcast_status("%s disconnected." % pname)

	if phase == Phase.GAME_OVER:
		return

	# If they are blocking disprove, auto-reveal their first matching card.
	if phase == Phase.DISPROVE and current_disprover != null and current_disprover.player_id == character_id:
		if current_disprove_matches.size() > 0:
			_execute_submit_disprove(current_disprove_matches[0])
		return

	# If it's their turn, skip to the next connected non-eliminated player.
	var active = get_active_player()
	if active != null and active.player_id == character_id:
		if _get_connected_active_players_count() == 0:
			return
		_force_advance_turn()


# --- Mode & Identity Helpers ---

func is_online() -> bool:
	return net != null and net.is_online()


func is_host() -> bool:
	return not is_online() or multiplayer.is_server()


func get_local_player_id() -> String:
	if not is_online():
		return ""
	return str(net.local_character_id)


func get_local_player():
	if not is_online():
		return get_active_player()
	return _find_player_by_id(get_local_player_id())


func is_local_players_turn() -> bool:
	if not is_online():
		return true
	var active = get_active_player()
	return active != null and active.player_id == get_local_player_id()


func is_local_player_disprover() -> bool:
	if not is_online():
		return true
	return current_disprover != null and current_disprover.player_id == get_local_player_id()


func _sender_owns_player(sender_id: int, player_obj) -> bool:
	if not is_online():
		return true
	if player_obj == null or net == null:
		return false
	var expected_peer: int = net.get_peer_for_character(player_obj.player_id)
	return expected_peer != 0 and sender_id == expected_peer


# --- Setup ---

func setup_game(player_ids: Array = [], seed_value: int = -1) -> void:
	if is_online() and not is_host():
		return

	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()

	disconnected_players.clear()
	_reset_state_for_setup()

	var chosen_ids: Array[String] = _resolve_player_ids(player_ids)
	var names_map: Dictionary = net.get_roster_names_map() if is_online() else {}
	var deck_data: Dictionary = DeckManager.setup_game_deck(chosen_ids.size(), rng)
	envelope = deck_data["envelope"]
	all_cards = deck_data["all_cards"]
	var hands: Array = deck_data["hands"]

	_spawn_tokens(chosen_ids, names_map)

	for i in range(players.size()):
		players[i].hand = hands[i]

	turn_number = 1
	_sync_active_token_highlights()
	_set_phase(Phase.TURN_START)
	turn_started.emit(get_active_player(), turn_number)
	var ready_msg: String = "%s's turn (ready)." % get_active_player().display_name
	status_message.emit(ready_msg)

	if is_online():
		# Public setup without any hands or envelope data.
		for p in players:
			var peer_id: int = net.get_peer_for_character(p.player_id)
			if peer_id != 0 and peer_id != 1 and net.is_peer_connected_in_lobby(peer_id):
				_rpc_sync_setup.rpc_id(peer_id, chosen_ids, names_map)
				var card_ids: Array[String] = _cards_to_ids(p.hand)
				_rpc_receive_hand.rpc_id(peer_id, card_ids)
		# In online mode, skip the pass-and-play curtain and start Turn 1 immediately.
		begin_turn()


func _reset_state_for_setup() -> void:
	_clear_spawned_tokens()
	main_board.clear_destinations()
	phase = Phase.SETUP
	players.clear()
	current_player_index = 0
	turn_number = 0
	last_roll = Vector2i.ZERO
	last_roll_total = 0
	current_suggestion.clear()
	disprove_queue.clear()
	current_disprover = null
	current_disprove_matches.clear()
	last_disprove_result.clear()
	winner = null
	envelope.clear()


func _spawn_tokens(chosen_ids: Array[String], names_map: Dictionary = {}) -> void:
	var reusing_template: bool = false
	for pid in chosen_ids:
		var token = null
		if pid == "peacock" and template_player != null and not reusing_template:
			token = template_player
			reusing_template = true
		else:
			token = PlayerScene.instantiate()
			get_parent().add_child(token)
			spawned_tokens.append(token)

		token.visible = true
		token.player_id = pid
		var char_name: String = CHARACTER_NAMES.get(pid, pid.capitalize())
		if names_map.has(pid) and str(names_map[pid]) != "":
			token.display_name = "%s (%s)" % [char_name, str(names_map[pid])]
		else:
			token.display_name = char_name
		token.start_cell = BoardData.get_start_cell(pid)
		token.current_room = ""
		token.is_eliminated = false
		token.is_ai = false
		token.was_pulled_into_room = false
		token.has_suggested_this_turn = false
		token.hand = []
		token.modulate = CHARACTER_COLORS.get(pid, Color.WHITE)
		token.update_visuals()
		players.append(token)

	if template_player != null and not reusing_template:
		template_player.visible = false

	main_board.register_tokens(players)
	for token in players:
		main_board.move_player_to_cell(token, token.start_cell, false)


func _resolve_player_ids(requested: Array) -> Array[String]:
	var result: Array[String] = []
	if requested.size() > 0:
		for raw_id in requested:
			var pid: String = str(raw_id)
			if pid in TURN_ORDER and pid not in result:
				result.append(pid)
	else:
		var count: int = clampi(default_player_count, 2, TURN_ORDER.size())
		for i in range(count):
			result.append(TURN_ORDER[i])

	if result.size() < 2:
		result.clear()
		for i in range(2):
			result.append(TURN_ORDER[i])
	return result


func _clear_spawned_tokens() -> void:
	for token in spawned_tokens:
		if is_instance_valid(token):
			token.queue_free()
	spawned_tokens.clear()


func _cards_to_ids(cards: Array) -> Array[String]:
	var ids: Array[String] = []
	for card in cards:
		if card != null:
			ids.append(str(card.id))
	return ids


func _ids_to_cards(card_ids: Array) -> Array:
	if all_cards.is_empty():
		all_cards = DeckManager.create_all_cards()
	var result: Array = []
	for cid in card_ids:
		var card = DeckManager.get_card_by_id(all_cards, str(cid))
		if card != null:
			result.append(card)
	return result


func _envelope_to_ids(env: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in ["character", "weapon", "room"]:
		if env.has(key) and env[key] != null:
			out[key] = str(env[key].id)
	return out


func _ids_to_envelope(env_ids: Dictionary) -> Dictionary:
	if all_cards.is_empty():
		all_cards = DeckManager.create_all_cards()
	var out: Dictionary = {}
	for key in ["character", "weapon", "room"]:
		if env_ids.has(key):
			out[key] = DeckManager.get_card_by_id(all_cards, str(env_ids[key]))
	return out


# --- Queries ---

func get_active_player():
	if players.is_empty():
		return null
	return players[current_player_index]


func get_active_players_count() -> int:
	var count: int = 0
	for p in players:
		if not p.is_eliminated:
			count += 1
	return count


func _get_connected_active_players_count() -> int:
	var count: int = 0
	for p in players:
		if not p.is_eliminated and not disconnected_players.has(p.player_id):
			count += 1
	return count


func get_phase_name() -> String:
	match phase:
		Phase.SETUP:
			return "SETUP"
		Phase.TURN_START:
			return "TURN_START"
		Phase.ROLL_OR_PASSAGE:
			return "ROLL_OR_PASSAGE"
		Phase.MOVE:
			return "MOVE"
		Phase.SUGGEST_OR_ACCUSE:
			return "SUGGEST_OR_ACCUSE"
		Phase.DISPROVE:
			return "DISPROVE"
		Phase.TURN_END:
			return "TURN_END"
		Phase.GAME_OVER:
			return "GAME_OVER"
		_:
			return "UNKNOWN"


func can_roll_dice() -> bool:
	var p = get_active_player()
	return phase == Phase.ROLL_OR_PASSAGE and p != null and not p.is_eliminated


func can_use_secret_passage() -> bool:
	var p = get_active_player()
	return phase == Phase.ROLL_OR_PASSAGE and p != null and not p.is_eliminated and main_board.can_use_secret_passage(p)


func can_stay_and_suggest() -> bool:
	var p = get_active_player()
	return (
		phase == Phase.ROLL_OR_PASSAGE
		and p != null
		and not p.is_eliminated
		and p.current_room != ""
		and p.was_pulled_into_room
	)


func can_make_suggestion() -> bool:
	var p = get_active_player()
	return (
		phase == Phase.SUGGEST_OR_ACCUSE
		and p != null
		and not p.is_eliminated
		and p.current_room != ""
		and not p.has_suggested_this_turn
	)


func can_make_accusation() -> bool:
	var p = get_active_player()
	if p == null or p.is_eliminated:
		return false
	return phase in [
		Phase.ROLL_OR_PASSAGE,
		Phase.MOVE,
		Phase.SUGGEST_OR_ACCUSE,
		Phase.TURN_END,
	]


func can_end_turn() -> bool:
	return phase == Phase.TURN_END


# --- Public Request Wrappers (use these from HUD & Board) ---

func request_begin_turn() -> void:
	if not is_online():
		begin_turn()
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			begin_turn()
	else:
		_rpc_request_begin_turn.rpc_id(1)


func request_roll_dice() -> void:
	if not is_online():
		roll_dice()
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			roll_dice()
	else:
		_rpc_request_roll_dice.rpc_id(1)


func request_use_secret_passage() -> void:
	if not is_online():
		use_secret_passage()
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			use_secret_passage()
	else:
		_rpc_request_use_secret_passage.rpc_id(1)


func request_stay_and_suggest() -> void:
	if not is_online():
		stay_and_suggest()
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			stay_and_suggest()
	else:
		_rpc_request_stay_and_suggest.rpc_id(1)


func request_move_to_destination(cell: Vector2i) -> void:
	if not is_online():
		move_to_destination(cell)
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			move_to_destination(cell)
	else:
		_rpc_request_move.rpc_id(1, cell)


func request_make_suggestion(character_id: String, weapon_id: String) -> void:
	if not is_online():
		make_suggestion(character_id, weapon_id)
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			make_suggestion(character_id, weapon_id)
	else:
		_rpc_request_suggestion.rpc_id(1, character_id, weapon_id)


func request_skip_suggestion() -> void:
	if not is_online():
		skip_suggestion()
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			skip_suggestion()
	else:
		_rpc_request_skip_suggestion.rpc_id(1)


func request_submit_disprove(card_id: String) -> void:
	if not is_online():
		var card = DeckManager.get_card_by_id(current_disprove_matches, card_id)
		if card != null:
			submit_disprove(card)
	elif is_host():
		if _sender_owns_player(1, current_disprover):
			var card = DeckManager.get_card_by_id(current_disprove_matches, card_id)
			if card != null:
				submit_disprove(card)
	else:
		_rpc_request_disprove.rpc_id(1, card_id)


func request_make_accusation(character_id: String, weapon_id: String, room_id: String) -> void:
	if not is_online():
		make_accusation(character_id, weapon_id, room_id)
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			make_accusation(character_id, weapon_id, room_id)
	else:
		_rpc_request_accusation.rpc_id(1, character_id, weapon_id, room_id)


func request_end_turn() -> void:
	if not is_online():
		end_turn()
	elif is_host():
		if _sender_owns_player(1, get_active_player()):
			end_turn()
	else:
		_rpc_request_end_turn.rpc_id(1)


func request_play_again() -> void:
	if is_online():
		if not is_host():
			return
		var ordered_ids: Array = []
		for entry in net.locked_roster:
			var pid: int = int(entry["peer_id"])
			if net.is_peer_connected_in_lobby(pid):
				ordered_ids.append(str(entry["character_id"]))
		if ordered_ids.size() >= 2:
			setup_game(ordered_ids)
	else:
		setup_game()


# --- Authoritative Game Logic ---

func begin_turn() -> bool:
	if is_online() and not is_host():
		return false
	if phase != Phase.TURN_START:
		return false
	var p = get_active_player()
	if p == null or p.is_eliminated:
		return false
	p.reset_turn_flags()
	_set_phase(Phase.ROLL_OR_PASSAGE)
	if is_online():
		_rpc_sync_turn_active.rpc(current_player_index, turn_number, Phase.ROLL_OR_PASSAGE)
	return true


func roll_dice() -> int:
	if is_online() and not is_host():
		return 0
	if not can_roll_dice():
		return 0

	var d1: int = rng.randi_range(1, 6)
	var d2: int = rng.randi_range(1, 6)
	last_roll = Vector2i(d1, d2)
	last_roll_total = d1 + d2
	_play_sfx("dice")
	dice_rolled.emit(d1, d2, last_roll_total)

	var p = get_active_player()
	var destinations: Array[Vector2i] = main_board.generate_destinations_for_player(p, last_roll_total)
	var msg: String
	var next_phase: Phase
	if destinations.is_empty():
		main_board.clear_destinations()
		msg = "%s rolled %d but has no valid moves." % [p.display_name, last_roll_total]
		next_phase = Phase.SUGGEST_OR_ACCUSE if p.current_room != "" else Phase.TURN_END
	else:
		if is_local_players_turn():
			main_board.show_destinations(destinations)
		else:
			# Keep valid_destinations on host for server-side validation without showing clickable tiles.
			main_board.valid_destinations = destinations.duplicate()
			main_board.highlights.clear()
		msg = "%s rolled %d (%d + %d)." % [p.display_name, last_roll_total, d1, d2]
		next_phase = Phase.MOVE

	status_message.emit(msg)
	_set_phase(next_phase)

	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			var peer_is_active: bool = peer_id == net.get_peer_for_character(p.player_id)
			var dests_for_peer: Array = destinations if peer_is_active else []
			_rpc_sync_dice_roll.rpc_id(peer_id, d1, d2, last_roll_total, int(next_phase), dests_for_peer, msg)
		)
	return last_roll_total


func use_secret_passage() -> bool:
	if is_online() and not is_host():
		return false
	if not can_use_secret_passage():
		return false

	var p = get_active_player()
	var target_room: String = main_board.get_secret_passage_target(p)
	if not main_board.use_secret_passage(p, true, true):
		return false

	_play_sfx("door")
	p.was_pulled_into_room = false
	main_board.clear_destinations()
	var msg: String = "%s took the secret passage to %s." % [p.display_name, BoardData.get_room_display_name(target_room)]
	status_message.emit(msg)
	_set_phase(Phase.SUGGEST_OR_ACCUSE)

	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			_rpc_sync_move_room.rpc_id(peer_id, p.player_id, target_room, Vector2i(-1, -1), int(Phase.SUGGEST_OR_ACCUSE), msg)
		)
	return true


func stay_and_suggest() -> bool:
	if is_online() and not is_host():
		return false
	if not can_stay_and_suggest():
		return false

	var p = get_active_player()
	p.was_pulled_into_room = false
	main_board.clear_destinations()
	var msg: String = "%s stays in the %s to make a suggestion." % [p.display_name, BoardData.get_room_display_name(p.current_room)]
	status_message.emit(msg)
	_set_phase(Phase.SUGGEST_OR_ACCUSE)

	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			_rpc_sync_stay_and_suggest.rpc_id(peer_id, p.player_id, int(Phase.SUGGEST_OR_ACCUSE), msg)
		)
	return true


func _on_board_destination_selected(cell: Vector2i) -> void:
	if not is_local_players_turn():
		return
	request_move_to_destination(cell)


func move_to_destination(cell: Vector2i) -> bool:
	if is_online() and not is_host():
		return false
	if phase != Phase.MOVE:
		return false
	if cell not in main_board.valid_destinations:
		return false

	var p = get_active_player()
	main_board.clear_destinations()
	p.was_pulled_into_room = false

	var room_id: String = BoardData.get_room_for_door(cell)
	if room_id != "":
		if not main_board.move_player_to_room(p, room_id, true, true, cell):
			return false
		_play_sfx("door")
		var msg: String = "%s entered the %s." % [p.display_name, BoardData.get_room_display_name(room_id)]
		status_message.emit(msg)
		_set_phase(Phase.SUGGEST_OR_ACCUSE)
		if is_online():
			_send_to_remote_peers(func(peer_id: int):
				_rpc_sync_move_room.rpc_id(peer_id, p.player_id, room_id, cell, int(Phase.SUGGEST_OR_ACCUSE), msg)
			)
	else:
		if not main_board.move_player_to_cell(p, cell, true, true):
			return false
		_play_sfx("step")
		var msg: String = "%s moved to %s." % [p.display_name, cell]
		status_message.emit(msg)
		_set_phase(Phase.TURN_END)
		if is_online():
			_send_to_remote_peers(func(peer_id: int):
				_rpc_sync_move_cell.rpc_id(peer_id, p.player_id, cell, int(Phase.TURN_END), msg)
			)
	return true


func make_suggestion(character_id: String, weapon_id: String) -> bool:
	if is_online() and not is_host():
		return false
	if not can_make_suggestion():
		return false

	var p = get_active_player()
	var room_id: String = p.current_room
	p.has_suggested_this_turn = true
	p.was_pulled_into_room = false

	# Pull the named suspect token into the room if they are in this game.
	var pulled = _find_player_by_id(character_id)
	var pulled_id: String = ""
	if pulled != null and pulled != p:
		main_board.move_player_to_room(pulled, room_id, false)
		pulled.was_pulled_into_room = true
		pulled_id = pulled.player_id

	current_suggestion = {
		"suggester": p,
		"character_id": character_id,
		"weapon_id": weapon_id,
		"room_id": room_id,
	}
	last_disprove_result.clear()

	# Build clockwise disprove queue including eliminated players (standard Cluedo rule).
	disprove_queue.clear()
	for offset in range(1, players.size()):
		var idx: int = (current_player_index + offset) % players.size()
		disprove_queue.append(players[idx])

	var msg: String = "%s suggested %s with the %s in the %s." % [
		p.display_name,
		CHARACTER_NAMES.get(character_id, character_id),
		weapon_id.replace("_", " ").capitalize(),
		BoardData.get_room_display_name(room_id),
	]
	suggestion_made.emit(p, character_id, weapon_id, room_id)
	_play_sfx("suggest")
	status_message.emit(msg)
	_set_phase(Phase.DISPROVE)

	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			_rpc_sync_suggestion.rpc_id(peer_id, p.player_id, character_id, weapon_id, room_id, pulled_id, msg)
		)

	_advance_disprove()
	return true


func skip_suggestion() -> bool:
	if is_online() and not is_host():
		return false
	if phase != Phase.SUGGEST_OR_ACCUSE:
		return false
	_set_phase(Phase.TURN_END)
	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			_rpc_sync_phase.rpc_id(peer_id, int(Phase.TURN_END))
		)
	return true


func _advance_disprove() -> void:
	while disprove_queue.size() > 0:
		var candidate = disprove_queue.pop_front()
		var matches: Array = DeckManager.find_matching_cards(
			candidate.hand,
			current_suggestion["character_id"],
			current_suggestion["weapon_id"],
			current_suggestion["room_id"]
		)
		if matches.is_empty():
			_broadcast_status("%s cannot disprove." % candidate.display_name)
			continue

		current_disprover = candidate
		current_disprove_matches = matches

		if is_online():
			# Auto-disprove if candidate disconnected so the game cannot stall.
			if disconnected_players.has(candidate.player_id):
				_execute_submit_disprove(matches[0])
				return

			var disprover_peer: int = net.get_peer_for_character(candidate.player_id)
			if disprover_peer == 1:
				disprove_prompted.emit(candidate, matches, current_suggestion)
			else:
				disprove_waiting.emit(candidate)
				var match_ids: Array[String] = _cards_to_ids(matches)
				var suggester = current_suggestion["suggester"]
				_rpc_receive_disprove_prompt.rpc_id(
					disprover_peer,
					candidate.player_id,
					match_ids,
					suggester.player_id,
					current_suggestion["character_id"],
					current_suggestion["weapon_id"],
					current_suggestion["room_id"]
				)

			_send_to_remote_peers(func(peer_id: int):
				if peer_id != disprover_peer:
					_rpc_sync_disprove_waiting.rpc_id(peer_id, candidate.player_id)
			)
		else:
			disprove_prompted.emit(candidate, matches, current_suggestion)
		return

	# No one could disprove
	current_disprover = null
	current_disprove_matches.clear()
	last_disprove_result = {"disprover": null, "card": null}
	var msg: String = "No one could disprove the suggestion."
	suggestion_disproved.emit(null, null)
	status_message.emit(msg)
	_set_phase(Phase.TURN_END)
	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			_rpc_sync_no_disprove.rpc_id(peer_id, msg)
		)


func submit_disprove(card) -> bool:
	if is_online() and not is_host():
		return false
	if phase != Phase.DISPROVE or current_disprover == null:
		return false
	if card not in current_disprove_matches:
		return false
	return _execute_submit_disprove(card)


func _execute_submit_disprove(card) -> bool:
	var disprover = current_disprover
	var suggester = current_suggestion.get("suggester", null)
	current_disprover = null
	current_disprove_matches.clear()
	disprove_queue.clear()
	last_disprove_result = {"disprover": disprover, "card": card}
	_play_sfx("disprove")

	var msg: String = "%s disproved the suggestion." % disprover.display_name

	if is_online():
		var suggester_peer: int = net.get_peer_for_character(suggester.player_id) if suggester != null else 0
		# Private card reveal ONLY to suggester.
		if suggester_peer == 1:
			suggestion_disproved.emit(disprover, card)
		else:
			suggestion_disproved_public.emit(disprover)

		status_message.emit(msg)
		_set_phase(Phase.TURN_END)

		_send_to_remote_peers(func(peer_id: int):
			if peer_id == suggester_peer:
				_rpc_receive_disprove_card.rpc_id(peer_id, disprover.player_id, str(card.id), msg)
			else:
				_rpc_sync_disprove_public.rpc_id(peer_id, disprover.player_id, msg)
		)
	else:
		suggestion_disproved.emit(disprover, card)
		status_message.emit(msg)
		_set_phase(Phase.TURN_END)
	return true


func make_accusation(character_id: String, weapon_id: String, room_id: String) -> bool:
	if is_online() and not is_host():
		return false
	if not can_make_accusation():
		return false

	var p = get_active_player()
	var is_correct: bool = DeckManager.check_accusation(envelope, character_id, weapon_id, room_id)
	main_board.clear_destinations()
	accusation_result.emit(p, is_correct, character_id, weapon_id, room_id)

	if is_correct:
		winner = p
		_play_sfx("win")
		var msg: String = "%s solved the mystery and wins!" % p.display_name
		status_message.emit(msg)
		_sync_active_token_highlights(false)
		_set_phase(Phase.GAME_OVER)
		game_over.emit(winner, envelope)
		if is_online():
			var env_ids: Dictionary = _envelope_to_ids(envelope)
			_send_to_remote_peers(func(peer_id: int):
				_rpc_sync_accusation.rpc_id(peer_id, p.player_id, true, character_id, weapon_id, room_id, msg)
				_rpc_sync_game_over.rpc_id(peer_id, p.player_id, env_ids)
			)
	else:
		p.is_eliminated = true
		p.update_visuals()
		_play_sfx("eliminated")
		player_eliminated.emit(p)
		var msg: String = "%s made a false accusation and is eliminated." % p.display_name
		status_message.emit(msg)
		if get_active_players_count() == 0:
			winner = null
			_sync_active_token_highlights(false)
			_set_phase(Phase.GAME_OVER)
			game_over.emit(null, envelope)
			if is_online():
				var env_ids: Dictionary = _envelope_to_ids(envelope)
				_send_to_remote_peers(func(peer_id: int):
					_rpc_sync_accusation.rpc_id(peer_id, p.player_id, false, character_id, weapon_id, room_id, msg)
					_rpc_sync_game_over.rpc_id(peer_id, "", env_ids)
				)
		else:
			_set_phase(Phase.TURN_END)
			if is_online():
				_send_to_remote_peers(func(peer_id: int):
					_rpc_sync_accusation.rpc_id(peer_id, p.player_id, false, character_id, weapon_id, room_id, msg)
					_rpc_sync_phase.rpc_id(peer_id, int(Phase.TURN_END))
				)
	return is_correct


func end_turn() -> bool:
	if is_online() and not is_host():
		return false
	if not can_end_turn():
		return false
	return _force_advance_turn()


func _force_advance_turn() -> bool:
	main_board.clear_destinations()
	if get_active_players_count() == 0:
		winner = null
		_sync_active_token_highlights(false)
		_set_phase(Phase.GAME_OVER)
		game_over.emit(null, envelope)
		if is_online():
			var env_ids: Dictionary = _envelope_to_ids(envelope)
			_send_to_remote_peers(func(peer_id: int):
				_rpc_sync_game_over.rpc_id(peer_id, "", env_ids)
			)
		return true

	for _step in range(players.size()):
		current_player_index = (current_player_index + 1) % players.size()
		var cand = players[current_player_index]
		if cand.is_eliminated:
			continue
		if is_online() and disconnected_players.has(cand.player_id) and _get_connected_active_players_count() > 0:
			continue
		break

	turn_number += 1
	var next_player = get_active_player()
	next_player.reset_turn_flags()
	_sync_active_token_highlights()
	_set_phase(Phase.TURN_START)
	turn_started.emit(next_player, turn_number)
	var msg: String = "%s's turn (ready)." % next_player.display_name
	status_message.emit(msg)

	if is_online():
		begin_turn()
	return true


# --- Helpers ---

func _find_player_by_id(player_id: String):
	for p in players:
		if p.player_id == player_id:
			return p
	return null


func _sync_active_token_highlights(show_active: bool = true) -> void:
	var active = get_active_player() if show_active else null
	for p in players:
		if is_instance_valid(p):
			p.set_active_turn(p == active)


func _play_sfx(sfx_name: String) -> void:
	if sfx != null and sfx.has_method("play"):
		sfx.play(sfx_name)


func _set_phase(new_phase: Phase) -> void:
	phase = new_phase
	phase_changed.emit(phase, get_active_player())


func _broadcast_status(text: String) -> void:
	status_message.emit(text)
	if is_online():
		_send_to_remote_peers(func(peer_id: int):
			_rpc_sync_status.rpc_id(peer_id, text)
		)


func _send_to_remote_peers(callback: Callable) -> void:
	if not is_online() or not is_host():
		return
	for p in players:
		var peer_id: int = net.get_peer_for_character(p.player_id)
		if peer_id != 0 and peer_id != 1 and net.is_peer_connected_in_lobby(peer_id):
			callback.call(peer_id)


# --- Client -> Server RPCs ---

@rpc("any_peer", "reliable")
func _rpc_request_begin_turn() -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		begin_turn()


@rpc("any_peer", "reliable")
func _rpc_request_roll_dice() -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		roll_dice()


@rpc("any_peer", "reliable")
func _rpc_request_use_secret_passage() -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		use_secret_passage()


@rpc("any_peer", "reliable")
func _rpc_request_stay_and_suggest() -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		stay_and_suggest()


@rpc("any_peer", "reliable")
func _rpc_request_move(cell: Vector2i) -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		move_to_destination(cell)


@rpc("any_peer", "reliable")
func _rpc_request_suggestion(character_id: String, weapon_id: String) -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		make_suggestion(character_id, weapon_id)


@rpc("any_peer", "reliable")
func _rpc_request_skip_suggestion() -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		skip_suggestion()


@rpc("any_peer", "reliable")
func _rpc_request_disprove(card_id: String) -> void:
	if not is_host():
		return
	if not _sender_owns_player(multiplayer.get_remote_sender_id(), current_disprover):
		return
	var card = DeckManager.get_card_by_id(current_disprove_matches, card_id)
	if card != null:
		submit_disprove(card)


@rpc("any_peer", "reliable")
func _rpc_request_accusation(character_id: String, weapon_id: String, room_id: String) -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		make_accusation(character_id, weapon_id, room_id)


@rpc("any_peer", "reliable")
func _rpc_request_end_turn() -> void:
	if not is_host():
		return
	if _sender_owns_player(multiplayer.get_remote_sender_id(), get_active_player()):
		end_turn()


# --- Server -> Client RPCs ---

@rpc("authority", "reliable")
func _rpc_sync_setup(chosen_ids: Array, names_map: Dictionary) -> void:
	_reset_state_for_setup()
	all_cards = DeckManager.create_all_cards()
	var typed_ids: Array[String] = []
	for raw_id in chosen_ids:
		typed_ids.append(str(raw_id))
	_spawn_tokens(typed_ids, names_map)
	turn_number = 1
	_sync_active_token_highlights()
	_set_phase(Phase.TURN_START)


@rpc("authority", "reliable")
func _rpc_receive_hand(card_ids: Array) -> void:
	var me = _find_player_by_id(get_local_player_id())
	if me != null:
		me.hand = _ids_to_cards(card_ids)


@rpc("authority", "reliable")
func _rpc_sync_turn_active(active_index: int, new_turn_number: int, new_phase: int) -> void:
	current_player_index = active_index
	turn_number = new_turn_number
	main_board.clear_destinations()
	var active = get_active_player()
	if active != null:
		active.reset_turn_flags()
	_sync_active_token_highlights()
	turn_started.emit(active, turn_number)
	_set_phase(new_phase as Phase)
	if active != null:
		status_message.emit("%s's turn." % active.display_name)


@rpc("authority", "reliable")
func _rpc_sync_dice_roll(d1: int, d2: int, total: int, next_phase: int, destinations: Array, msg: String) -> void:
	last_roll = Vector2i(d1, d2)
	last_roll_total = total
	_play_sfx("dice")
	dice_rolled.emit(d1, d2, total)
	if destinations.size() > 0 and is_local_players_turn():
		var typed_dests: Array[Vector2i] = []
		for c in destinations:
			typed_dests.append(c)
		main_board.show_destinations(typed_dests)
	else:
		main_board.clear_destinations()
	status_message.emit(msg)
	_set_phase(next_phase as Phase)


@rpc("authority", "reliable")
func _rpc_sync_move_cell(player_id: String, cell: Vector2i, next_phase: int, msg: String) -> void:
	var p = _find_player_by_id(player_id)
	main_board.clear_destinations()
	if p != null:
		p.was_pulled_into_room = false
		main_board.move_player_to_cell(p, cell, true, true)
	_play_sfx("step")
	status_message.emit(msg)
	_set_phase(next_phase as Phase)


@rpc("authority", "reliable")
func _rpc_sync_move_room(player_id: String, room_id: String, door_hint: Vector2i, next_phase: int, msg: String) -> void:
	var p = _find_player_by_id(player_id)
	main_board.clear_destinations()
	if p != null:
		p.was_pulled_into_room = false
		main_board.move_player_to_room(p, room_id, true, true, door_hint)
	_play_sfx("door")
	status_message.emit(msg)
	_set_phase(next_phase as Phase)


@rpc("authority", "reliable")
func _rpc_sync_stay_and_suggest(player_id: String, next_phase: int, msg: String) -> void:
	var p = _find_player_by_id(player_id)
	main_board.clear_destinations()
	if p != null:
		p.was_pulled_into_room = false
	status_message.emit(msg)
	_set_phase(next_phase as Phase)


@rpc("authority", "reliable")
func _rpc_sync_suggestion(suggester_id: String, character_id: String, weapon_id: String, room_id: String, pulled_id: String, msg: String) -> void:
	var suggester = _find_player_by_id(suggester_id)
	if suggester != null:
		suggester.has_suggested_this_turn = true
		suggester.was_pulled_into_room = false
	if pulled_id != "":
		var pulled = _find_player_by_id(pulled_id)
		if pulled != null:
			main_board.move_player_to_room(pulled, room_id, false)
			pulled.was_pulled_into_room = true
	current_suggestion = {
		"suggester": suggester,
		"character_id": character_id,
		"weapon_id": weapon_id,
		"room_id": room_id,
	}
	_play_sfx("suggest")
	suggestion_made.emit(suggester, character_id, weapon_id, room_id)
	status_message.emit(msg)
	_set_phase(Phase.DISPROVE)


@rpc("authority", "reliable")
func _rpc_receive_disprove_prompt(disprover_id: String, match_ids: Array, suggester_id: String, character_id: String, weapon_id: String, room_id: String) -> void:
	var disprover = _find_player_by_id(disprover_id)
	var suggester = _find_player_by_id(suggester_id)
	var matches: Array = _ids_to_cards(match_ids)
	current_disprover = disprover
	current_disprove_matches = matches
	current_suggestion = {
		"suggester": suggester,
		"character_id": character_id,
		"weapon_id": weapon_id,
		"room_id": room_id,
	}
	disprove_prompted.emit(disprover, matches, current_suggestion)


@rpc("authority", "reliable")
func _rpc_sync_disprove_waiting(disprover_id: String) -> void:
	var disprover = _find_player_by_id(disprover_id)
	current_disprover = disprover
	current_disprove_matches.clear()
	disprove_waiting.emit(disprover)
	if disprover != null:
		status_message.emit("Waiting for %s to disprove..." % disprover.display_name)


@rpc("authority", "reliable")
func _rpc_sync_no_disprove(msg: String) -> void:
	current_disprover = null
	current_disprove_matches.clear()
	suggestion_disproved.emit(null, null)
	status_message.emit(msg)
	_set_phase(Phase.TURN_END)


@rpc("authority", "reliable")
func _rpc_receive_disprove_card(disprover_id: String, card_id: String, msg: String) -> void:
	var disprover = _find_player_by_id(disprover_id)
	var card = DeckManager.get_card_by_id(all_cards, card_id)
	current_disprover = null
	current_disprove_matches.clear()
	_play_sfx("disprove")
	suggestion_disproved.emit(disprover, card)
	status_message.emit(msg)
	_set_phase(Phase.TURN_END)


@rpc("authority", "reliable")
func _rpc_sync_disprove_public(disprover_id: String, msg: String) -> void:
	var disprover = _find_player_by_id(disprover_id)
	current_disprover = null
	current_disprove_matches.clear()
	_play_sfx("disprove")
	suggestion_disproved_public.emit(disprover)
	status_message.emit(msg)
	_set_phase(Phase.TURN_END)


@rpc("authority", "reliable")
func _rpc_sync_accusation(accuser_id: String, is_correct: bool, character_id: String, weapon_id: String, room_id: String, msg: String) -> void:
	var accuser = _find_player_by_id(accuser_id)
	main_board.clear_destinations()
	if not is_correct and accuser != null:
		accuser.is_eliminated = true
		accuser.update_visuals()
		_play_sfx("eliminated")
		player_eliminated.emit(accuser)
	elif is_correct:
		_play_sfx("win")
	accusation_result.emit(accuser, is_correct, character_id, weapon_id, room_id)
	status_message.emit(msg)


@rpc("authority", "reliable")
func _rpc_sync_game_over(winner_id: String, env_ids: Dictionary) -> void:
	winner = _find_player_by_id(winner_id) if winner_id != "" else null
	envelope = _ids_to_envelope(env_ids)
	_sync_active_token_highlights(false)
	_set_phase(Phase.GAME_OVER)
	game_over.emit(winner, envelope)


@rpc("authority", "reliable")
func _rpc_sync_phase(new_phase: int) -> void:
	_set_phase(new_phase as Phase)


@rpc("authority", "reliable")
func _rpc_sync_status(text: String) -> void:
	status_message.emit(text)
