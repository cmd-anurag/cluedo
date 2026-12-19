extends RefCounted

const ROOMS: Dictionary = {
	"kitchen": {
		"display_name": "Kitchen",
		"doors": [Vector2i(4, 6)],
		"slots": [
			Vector2i(1, 2),
			Vector2i(2, 2),
			Vector2i(3, 2),
			Vector2i(1, 4),
			Vector2i(2, 4),
			Vector2i(3, 4),
		],
		"secret_passage": "study",
	},
	"ballroom": {
		"display_name": "Ballroom",
		"doors": [
			Vector2i(8, 5),
			Vector2i(9, 7),
			Vector2i(15, 7),
			Vector2i(16, 5),
		],
		"slots": [
			Vector2i(10, 3),
			Vector2i(12, 3),
			Vector2i(14, 3),
			Vector2i(10, 5),
			Vector2i(12, 5),
			Vector2i(14, 5),
		],
		"secret_passage": "",
	},
	"conservatory": {
		"display_name": "Conservatory",
		"doors": [Vector2i(21, 5)],
		"slots": [
			Vector2i(20, 1),
			Vector2i(22, 1),
			Vector2i(20, 2),
			Vector2i(22, 2),
			Vector2i(20, 3),
			Vector2i(22, 3),
		],
		"secret_passage": "lounge",
	},
	"dining_room": {
		"display_name": "Dining Room",
		"doors": [
			Vector2i(7, 12),
			Vector2i(6, 15),
		],
		"slots": [
			Vector2i(1, 11),
			Vector2i(3, 11),
			Vector2i(5, 11),
			Vector2i(1, 13),
			Vector2i(3, 13),
			Vector2i(5, 13),
		],
		"secret_passage": "",
	},
	"billiard_room": {
		"display_name": "Billiard Room",
		"doors": [
			Vector2i(19, 9),
			Vector2i(23, 12),
		],
		"slots": [
			Vector2i(20, 9),
			Vector2i(22, 9),
			Vector2i(20, 10),
			Vector2i(22, 10),
			Vector2i(20, 11),
			Vector2i(22, 11),
		],
		"secret_passage": "",
	},
	"library": {
		"display_name": "Library",
		"doors": [
			Vector2i(21, 14),
			Vector2i(18, 16),
		],
		"slots": [
			Vector2i(19, 15),
			Vector2i(21, 15),
			Vector2i(23, 15),
			Vector2i(19, 17),
			Vector2i(21, 17),
			Vector2i(23, 17),
		],
		"secret_passage": "",
	},
	"lounge": {
		"display_name": "Lounge",
		"doors": [Vector2i(7, 19)],
		"slots": [
			Vector2i(1, 21),
			Vector2i(3, 21),
			Vector2i(5, 21),
			Vector2i(1, 22),
			Vector2i(3, 22),
			Vector2i(5, 22),
		],
		"secret_passage": "conservatory",
	},
	"hall": {
		"display_name": "Hall",
		"doors": [
			Vector2i(12, 17),
			Vector2i(13, 17),
			Vector2i(15, 19),
		],
		"slots": [
			Vector2i(11, 19),
			Vector2i(13, 19),
			Vector2i(11, 21),
			Vector2i(13, 21),
			Vector2i(11, 22),
			Vector2i(13, 22),
		],
		"secret_passage": "",
	},
	"study": {
		"display_name": "Study",
		"doors": [Vector2i(18, 21)],
		"slots": [
			Vector2i(19, 22),
			Vector2i(21, 22),
			Vector2i(23, 22),
			Vector2i(19, 23),
			Vector2i(21, 23),
			Vector2i(23, 23),
		],
		"secret_passage": "kitchen",
	},
}

const DOOR_TO_ROOM: Dictionary = {
	Vector2i(4, 6): "kitchen",
	Vector2i(8, 5): "ballroom",
	Vector2i(9, 7): "ballroom",
	Vector2i(15, 7): "ballroom",
	Vector2i(16, 5): "ballroom",
	Vector2i(21, 5): "conservatory",
	Vector2i(7, 12): "dining_room",
	Vector2i(6, 15): "dining_room",
	Vector2i(19, 9): "billiard_room",
	Vector2i(23, 12): "billiard_room",
	Vector2i(21, 14): "library",
	Vector2i(18, 16): "library",
	Vector2i(7, 19): "lounge",
	Vector2i(12, 17): "hall",
	Vector2i(13, 17): "hall",
	Vector2i(15, 19): "hall",
	Vector2i(18, 21): "study",
}

const START_CELLS: Dictionary = {
	"white": Vector2i(9, 0),
	"green": Vector2i(15, 0),
	"peacock": Vector2i(24, 6),
	"scarlet": Vector2i(17, 24),
	"plum": Vector2i(8, 24),
	"mustard": Vector2i(0, 17),
}


static func get_room_for_door(door_cell: Vector2i) -> String:
	return DOOR_TO_ROOM.get(door_cell, "")


static func get_room_display_name(room_id: String) -> String:
	if not ROOMS.has(room_id):
		return ""
	return ROOMS[room_id]["display_name"]


static func get_room_doors(room_id: String) -> Array[Vector2i]:
	var doors: Array[Vector2i] = []
	if not ROOMS.has(room_id):
		return doors
	for d in ROOMS[room_id]["doors"]:
		doors.append(d)
	return doors


static func get_room_slots(room_id: String) -> Array[Vector2i]:
	var slots: Array[Vector2i] = []
	if not ROOMS.has(room_id):
		return slots
	for s in ROOMS[room_id]["slots"]:
		slots.append(s)
	return slots


static func get_available_room_slot(room_id: String, occupied_cells: Array[Vector2i] = []) -> Vector2i:
	var slots: Array[Vector2i] = get_room_slots(room_id)
	for slot in slots:
		if slot not in occupied_cells:
			return slot
	return slots[0] if slots.size() > 0 else Vector2i.ZERO


static func get_secret_passage_target(room_id: String) -> String:
	if not ROOMS.has(room_id):
		return ""
	return ROOMS[room_id]["secret_passage"]


static func get_start_cell(character_id: String) -> Vector2i:
	return START_CELLS.get(character_id, Vector2i(-1, -1))
