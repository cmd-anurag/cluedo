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
signal suggestion_disproved(disprover, card)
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

var winner = null
var rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	main_board.set_controller_managed(true)
	if not main_board.destination_selected.is_connected(_on_board_destination_selected):
		main_board.destination_selected.connect(_on_board_destination_selected)
	if auto_start:
		setup_game.call_deferred()


func setup_game(player_ids: Array = [], seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()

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

	var chosen_ids: Array[String] = _resolve_player_ids(player_ids)
	var deck_data: Dictionary = DeckManager.setup_game_deck(chosen_ids.size(), rng)
	envelope = deck_data["envelope"]
	all_cards = deck_data["all_cards"]
	var hands: Array = deck_data["hands"]

	var reusing_template: bool = false
	for i in range(chosen_ids.size()):
		var pid: String = chosen_ids[i]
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
		token.display_name = CHARACTER_NAMES.get(pid, pid.capitalize())
		token.start_cell = BoardData.get_start_cell(pid)
		token.current_room = ""
		token.is_eliminated = false
		token.is_ai = false
		token.was_pulled_into_room = false
		token.has_suggested_this_turn = false
		token.hand = hands[i]
		token.modulate = CHARACTER_COLORS.get(pid, Color.WHITE)
		token.update_visuals()
		players.append(token)

	if template_player != null and not reusing_template:
		template_player.visible = false

	main_board.register_tokens(players)
	for token in players:
		main_board.move_player_to_cell(token, token.start_cell, false)

	turn_number = 1
	_sync_active_token_highlights()
	_set_phase(Phase.TURN_START)
	turn_started.emit(get_active_player(), turn_number)
	status_message.emit("%s's turn (ready)." % get_active_player().display_name)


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


func begin_turn() -> bool:
	if phase != Phase.TURN_START:
		return false
	var p = get_active_player()
	if p == null or p.is_eliminated:
		return false
	p.reset_turn_flags()
	_set_phase(Phase.ROLL_OR_PASSAGE)
	return true


func roll_dice() -> int:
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
	if destinations.is_empty():
		main_board.clear_destinations()
		status_message.emit("%s rolled %d but has no valid moves." % [p.display_name, last_roll_total])
		if p.current_room != "":
			_set_phase(Phase.SUGGEST_OR_ACCUSE)
		else:
			_set_phase(Phase.TURN_END)
		return last_roll_total

	main_board.show_destinations(destinations)
	status_message.emit("%s rolled %d (%d + %d)." % [p.display_name, last_roll_total, d1, d2])
	_set_phase(Phase.MOVE)
	return last_roll_total


func use_secret_passage() -> bool:
	if not can_use_secret_passage():
		return false

	var p = get_active_player()
	var target_room: String = main_board.get_secret_passage_target(p)
	if not main_board.use_secret_passage(p, true, true):
		return false

	_play_sfx("door")
	p.was_pulled_into_room = false
	main_board.clear_destinations()
	status_message.emit("%s took the secret passage to %s." % [p.display_name, BoardData.get_room_display_name(target_room)])
	_set_phase(Phase.SUGGEST_OR_ACCUSE)
	return true


func stay_and_suggest() -> bool:
	if not can_stay_and_suggest():
		return false

	var p = get_active_player()
	p.was_pulled_into_room = false
	main_board.clear_destinations()
	status_message.emit("%s stays in the %s to make a suggestion." % [p.display_name, BoardData.get_room_display_name(p.current_room)])
	_set_phase(Phase.SUGGEST_OR_ACCUSE)
	return true


func _on_board_destination_selected(cell: Vector2i) -> void:
	move_to_destination(cell)


func move_to_destination(cell: Vector2i) -> bool:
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
		status_message.emit("%s entered the %s." % [p.display_name, BoardData.get_room_display_name(room_id)])
		_set_phase(Phase.SUGGEST_OR_ACCUSE)
	else:
		if not main_board.move_player_to_cell(p, cell, true, true):
			return false
		_play_sfx("step")
		status_message.emit("%s moved to %s." % [p.display_name, cell])
		_set_phase(Phase.TURN_END)
	return true


func make_suggestion(character_id: String, weapon_id: String) -> bool:
	if not can_make_suggestion():
		return false

	var p = get_active_player()
	var room_id: String = p.current_room
	p.has_suggested_this_turn = true
	p.was_pulled_into_room = false

	# Pull the named suspect token into the room if they are in this game.
	var pulled = _find_player_by_id(character_id)
	if pulled != null and pulled != p:
		main_board.move_player_to_room(pulled, room_id, false)
		pulled.was_pulled_into_room = true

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

	suggestion_made.emit(p, character_id, weapon_id, room_id)
	_play_sfx("suggest")
	status_message.emit("%s suggested %s with the %s in the %s." % [
		p.display_name,
		CHARACTER_NAMES.get(character_id, character_id),
		weapon_id.replace("_", " ").capitalize(),
		BoardData.get_room_display_name(room_id),
	])
	_set_phase(Phase.DISPROVE)
	_advance_disprove()
	return true


func skip_suggestion() -> bool:
	if phase != Phase.SUGGEST_OR_ACCUSE:
		return false
	_set_phase(Phase.TURN_END)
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
			status_message.emit("%s cannot disprove." % candidate.display_name)
			continue

		current_disprover = candidate
		current_disprove_matches = matches
		disprove_prompted.emit(candidate, matches, current_suggestion)
		return

	current_disprover = null
	current_disprove_matches.clear()
	last_disprove_result = {"disprover": null, "card": null}
	suggestion_disproved.emit(null, null)
	status_message.emit("No one could disprove the suggestion.")
	_set_phase(Phase.TURN_END)


func submit_disprove(card) -> bool:
	if phase != Phase.DISPROVE or current_disprover == null:
		return false
	if card not in current_disprove_matches:
		return false

	var disprover = current_disprover
	current_disprover = null
	current_disprove_matches.clear()
	disprove_queue.clear()
	last_disprove_result = {"disprover": disprover, "card": card}
	_play_sfx("disprove")
	suggestion_disproved.emit(disprover, card)
	status_message.emit("%s disproved the suggestion." % disprover.display_name)
	_set_phase(Phase.TURN_END)
	return true


func make_accusation(character_id: String, weapon_id: String, room_id: String) -> bool:
	if not can_make_accusation():
		return false

	var p = get_active_player()
	var is_correct: bool = DeckManager.check_accusation(envelope, character_id, weapon_id, room_id)
	main_board.clear_destinations()
	accusation_result.emit(p, is_correct, character_id, weapon_id, room_id)

	if is_correct:
		winner = p
		_play_sfx("win")
		status_message.emit("%s solved the mystery and wins!" % p.display_name)
		_sync_active_token_highlights(false)
		_set_phase(Phase.GAME_OVER)
		game_over.emit(winner, envelope)
	else:
		p.is_eliminated = true
		p.update_visuals()
		_play_sfx("eliminated")
		player_eliminated.emit(p)
		status_message.emit("%s made a false accusation and is eliminated." % p.display_name)
		if get_active_players_count() == 0:
			winner = null
			_sync_active_token_highlights(false)
			_set_phase(Phase.GAME_OVER)
			game_over.emit(null, envelope)
		else:
			_set_phase(Phase.TURN_END)
	return is_correct


func end_turn() -> bool:
	if not can_end_turn():
		return false

	main_board.clear_destinations()
	if get_active_players_count() == 0:
		winner = null
		_set_phase(Phase.GAME_OVER)
		game_over.emit(null, envelope)
		return true

	for _step in range(players.size()):
		current_player_index = (current_player_index + 1) % players.size()
		if not players[current_player_index].is_eliminated:
			break

	turn_number += 1
	var next_player = get_active_player()
	next_player.reset_turn_flags()
	_sync_active_token_highlights()
	_set_phase(Phase.TURN_START)
	turn_started.emit(next_player, turn_number)
	status_message.emit("%s's turn (ready)." % next_player.display_name)
	return true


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
