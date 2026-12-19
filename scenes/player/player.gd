extends Sprite2D

const INITIALS: Dictionary = {
	"scarlet": "S",
	"mustard": "M",
	"white": "W",
	"green": "G",
	"peacock": "Pe",
	"plum": "Pl",
}

@export var player_id: String = "peacock"
@export var display_name: String = "Mrs. Peacock"
@export var start_cell: Vector2i = Vector2i(24, 6)

var current_cell: Vector2i = Vector2i.ZERO
var current_room: String = ""
var is_eliminated: bool = false
var is_ai: bool = false
var was_pulled_into_room: bool = false
var has_suggested_this_turn: bool = false
var hand: Array = []

var is_active_turn: bool = false
var _badge_label: Label


func _ready() -> void:
	_ensure_badge()
	update_visuals()


func set_cell(cell: Vector2i, world_pos: Vector2) -> void:
	current_cell = cell
	global_position = world_pos


func reset_turn_flags() -> void:
	has_suggested_this_turn = false


func set_active_turn(active: bool) -> void:
	is_active_turn = active
	update_visuals()


func update_visuals() -> void:
	_ensure_badge()
	_badge_label.text = INITIALS.get(player_id, player_id.left(1).to_upper())
	var text_col: Color = Color(0.10, 0.10, 0.12) if player_id in ["white", "mustard"] else Color(0.98, 0.98, 0.98)
	var out_col: Color = Color(1.0, 1.0, 1.0, 0.9) if player_id in ["white", "mustard"] else Color(0.0, 0.0, 0.0, 0.9)
	_badge_label.add_theme_color_override("font_color", text_col)
	_badge_label.add_theme_color_override("font_outline_color", out_col)

	scale = Vector2(1.16, 1.16) if is_active_turn else Vector2.ONE
	z_index = 5 if is_active_turn else 2
	modulate.a = 0.55 if is_eliminated else 1.0
	queue_redraw()


func _ensure_badge() -> void:
	if _badge_label != null:
		return
	_badge_label = Label.new()
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge_label.position = Vector2(-12.0, -10.0)
	_badge_label.size = Vector2(24.0, 20.0)
	_badge_label.add_theme_font_size_override("font_size", 11)
	_badge_label.add_theme_constant_override("outline_size", 3)
	_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_badge_label)


func _draw() -> void:
	if is_active_turn:
		draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 32, Color(1.0, 0.92, 0.45, 0.95), 2.5, true)
