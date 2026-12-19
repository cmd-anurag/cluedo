class_name CardResource
extends Resource

enum Category {
	CHARACTER,
	WEAPON,
	ROOM,
}

@export var id: String = ""
@export var display_name: String = ""
@export var category: Category = Category.CHARACTER
@export var texture: Texture2D


func get_category_name() -> String:
	match category:
		Category.CHARACTER:
			return "Character"
		Category.WEAPON:
			return "Weapon"
		Category.ROOM:
			return "Room"
		_:
			return "Unknown"
