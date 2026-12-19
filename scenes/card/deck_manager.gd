extends RefCounted

const CardResourceScript = preload("res://scenes/card/card_resource.gd")

const CHARACTER_DEFINITIONS: Array[Dictionary] = [
	{"id": "green", "display_name": "Mr. Green", "texture_path": "res://data/cards/character/green.png"},
	{"id": "mustard", "display_name": "Col. Mustard", "texture_path": "res://data/cards/character/mustard.png"},
	{"id": "peacock", "display_name": "Mrs. Peacock", "texture_path": "res://data/cards/character/peacock.png"},
	{"id": "plum", "display_name": "Prof. Plum", "texture_path": "res://data/cards/character/plum.png"},
	{"id": "scarlet", "display_name": "Miss Scarlet", "texture_path": "res://data/cards/character/scarlet.png"},
	{"id": "white", "display_name": "Mrs. White", "texture_path": "res://data/cards/character/white.png"},
]

const WEAPON_DEFINITIONS: Array[Dictionary] = [
	{"id": "candlestick", "display_name": "Candlestick", "texture_path": "res://data/cards/weapon/candlestick.png"},
	{"id": "knife", "display_name": "Knife", "texture_path": "res://data/cards/weapon/knife.png"},
	{"id": "lead_pipe", "display_name": "Lead Pipe", "texture_path": "res://data/cards/weapon/lead_pipe.png"},
	{"id": "revolver", "display_name": "Revolver", "texture_path": "res://data/cards/weapon/revolver.png"},
	{"id": "rope", "display_name": "Rope", "texture_path": "res://data/cards/weapon/rope.png"},
	{"id": "wrench", "display_name": "Wrench", "texture_path": "res://data/cards/weapon/wrench.png"},
]

const ROOM_DEFINITIONS: Array[Dictionary] = [
	{"id": "ballroom", "display_name": "Ballroom", "texture_path": "res://data/cards/location/ballroom.png"},
	{"id": "billiard_room", "display_name": "Billiard Room", "texture_path": "res://data/cards/location/billiard_room.png"},
	{"id": "conservatory", "display_name": "Conservatory", "texture_path": "res://data/cards/location/conservatory.png"},
	{"id": "dining_room", "display_name": "Dining Room", "texture_path": "res://data/cards/location/dining_room.png"},
	{"id": "hall", "display_name": "Hall", "texture_path": "res://data/cards/location/hall.png"},
	{"id": "kitchen", "display_name": "Kitchen", "texture_path": "res://data/cards/location/kitchen.png"},
	{"id": "library", "display_name": "Library", "texture_path": "res://data/cards/location/library.png"},
	{"id": "lounge", "display_name": "Lounge", "texture_path": "res://data/cards/location/lounge.png"},
	{"id": "study", "display_name": "Study", "texture_path": "res://data/cards/location/study.png"},
]


static func _build_card(entry: Dictionary, category: int) -> Resource:
	var card: Resource = CardResourceScript.new()
	card.id = entry["id"]
	card.display_name = entry["display_name"]
	card.category = category
	card.texture = load(entry["texture_path"])
	return card


static func create_cards_by_category(category: int) -> Array[Resource]:
	var defs: Array[Dictionary]
	match category:
		CardResourceScript.Category.CHARACTER:
			defs = CHARACTER_DEFINITIONS
		CardResourceScript.Category.WEAPON:
			defs = WEAPON_DEFINITIONS
		CardResourceScript.Category.ROOM:
			defs = ROOM_DEFINITIONS
		_:
			push_warning("Unknown card category: %d" % category)
			return []

	var cards: Array[Resource] = []
	for entry in defs:
		cards.append(_build_card(entry, category))
	return cards


static func create_all_cards() -> Array[Resource]:
	var cards: Array[Resource] = []
	cards.append_array(create_cards_by_category(CardResourceScript.Category.CHARACTER))
	cards.append_array(create_cards_by_category(CardResourceScript.Category.WEAPON))
	cards.append_array(create_cards_by_category(CardResourceScript.Category.ROOM))
	return cards


static func get_card_by_id(cards: Array, card_id: String) -> Resource:
	for card in cards:
		if card != null and card.id == card_id:
			return card
	return null


static func _shuffle(items: Array, rng: RandomNumberGenerator) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = items[i]
		items[i] = items[j]
		items[j] = tmp


static func setup_game_deck(player_count: int, rng: RandomNumberGenerator = null) -> Dictionary:
	if player_count < 1:
		push_error("player_count must be >= 1, got %d" % player_count)
		return {}

	var generator: RandomNumberGenerator = rng
	if generator == null:
		generator = RandomNumberGenerator.new()
		generator.randomize()

	var characters: Array[Resource] = create_cards_by_category(CardResourceScript.Category.CHARACTER)
	var weapons: Array[Resource] = create_cards_by_category(CardResourceScript.Category.WEAPON)
	var rooms: Array[Resource] = create_cards_by_category(CardResourceScript.Category.ROOM)

	var all_cards: Array[Resource] = []
	all_cards.append_array(characters)
	all_cards.append_array(weapons)
	all_cards.append_array(rooms)

	var char_idx: int = generator.randi_range(0, characters.size() - 1)
	var weapon_idx: int = generator.randi_range(0, weapons.size() - 1)
	var room_idx: int = generator.randi_range(0, rooms.size() - 1)

	var envelope: Dictionary = {
		"character": characters.pop_at(char_idx),
		"weapon": weapons.pop_at(weapon_idx),
		"room": rooms.pop_at(room_idx),
	}

	var remaining: Array = []
	remaining.append_array(characters)
	remaining.append_array(weapons)
	remaining.append_array(rooms)
	_shuffle(remaining, generator)

	var hands: Array = []
	for _i in range(player_count):
		hands.append([])

	for i in range(remaining.size()):
		hands[i % player_count].append(remaining[i])

	return {
		"envelope": envelope,
		"hands": hands,
		"all_cards": all_cards,
	}


static func check_accusation(envelope: Dictionary, character_id: String, weapon_id: String, room_id: String) -> bool:
	if not envelope.has("character") or not envelope.has("weapon") or not envelope.has("room"):
		return false
	return (
		envelope["character"].id == character_id
		and envelope["weapon"].id == weapon_id
		and envelope["room"].id == room_id
	)


static func find_matching_cards(hand: Array, character_id: String, weapon_id: String, room_id: String) -> Array:
	var matches: Array = []
	for card in hand:
		if card == null:
			continue
		if card.id == character_id or card.id == weapon_id or card.id == room_id:
			matches.append(card)
	return matches
