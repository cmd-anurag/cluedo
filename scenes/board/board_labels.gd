extends Node2D

const TILE_SIZE: float = 32.0

# Label rects are derived from the painted Room.png regions in board.tscn.
const ROOM_LABELS: Array[Dictionary] = [
	{"name": "KITCHEN", "pos": Vector2(0.5, 0.9), "size": Vector2(5.0, 4.6), "sub": "↔ Study"},
	{"name": "BALLROOM", "pos": Vector2(8.5, 2.2), "size": Vector2(8.0, 4.5), "sub": ""},
	{"name": "CONSERVATORY", "pos": Vector2(19.3, 0.8), "size": Vector2(5.4, 4.2), "sub": "↔ Lounge"},
	{"name": "DINING ROOM", "pos": Vector2(0.5, 10.2), "size": Vector2(6.8, 4.8), "sub": ""},
	{"name": "BILLIARD\nROOM", "pos": Vector2(19.3, 8.8), "size": Vector2(5.4, 3.4), "sub": ""},
	{"name": "LIBRARY", "pos": Vector2(18.5, 14.8), "size": Vector2(6.0, 3.4), "sub": ""},
	{"name": "LOUNGE", "pos": Vector2(0.5, 19.6), "size": Vector2(6.8, 4.4), "sub": "↔ Conservatory"},
	{"name": "HALL", "pos": Vector2(10.5, 18.0), "size": Vector2(5.0, 5.8), "sub": ""},
	{"name": "STUDY", "pos": Vector2(18.5, 21.6), "size": Vector2(6.0, 2.4), "sub": "↔ Kitchen"},
]


func _ready() -> void:
	_build_labels()
	_build_center_badge()


func _build_labels() -> void:
	for entry in ROOM_LABELS:
		var box := VBoxContainer.new()
		box.position = entry["pos"] * TILE_SIZE
		box.size = entry["size"] * TILE_SIZE
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 1)
		add_child(box)

		var title := Label.new()
		title.text = entry["name"]
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 11)
		title.add_theme_color_override("font_color", Color(0.98, 0.94, 0.80, 0.90))
		title.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.92))
		title.add_theme_constant_override("outline_size", 3)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(title)

		var sub_text: String = entry["sub"]
		if sub_text != "":
			var sub := Label.new()
			sub.text = sub_text
			sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sub.add_theme_font_size_override("font_size", 9)
			sub.add_theme_color_override("font_color", Color(0.70, 0.90, 0.98, 0.88))
			sub.add_theme_color_override("font_outline_color", Color(0.05, 0.08, 0.12, 0.92))
			sub.add_theme_constant_override("outline_size", 2)
			sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(sub)


func _build_center_badge() -> void:
	# Center dead zone on the painted map is x:10..15, y:10..15 (6x6 tiles).
	var panel := PanelContainer.new()
	panel.position = Vector2(10.0, 10.0) * TILE_SIZE
	panel.size = Vector2(6.0, 6.0) * TILE_SIZE
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.14, 0.10, 0.12, 0.88)
	sb.border_color = Color(0.78, 0.64, 0.36, 0.85)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	var title := Label.new()
	title.text = "CLUEDO"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.48))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.03))
	title.add_theme_constant_override("outline_size", 3)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title)

	var sub := Label.new()
	sub.text = "CASE FILE"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.84, 0.78, 0.66))
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sub)
