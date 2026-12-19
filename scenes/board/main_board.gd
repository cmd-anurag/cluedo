extends TileMapLayer

signal player_moved(token, cell: Vector2i, room_id: String)
signal destination_selected(cell: Vector2i)

const HIGHLIGHT_SOURCE_ID: int = 0
const STEP_DURATION: float = 0.075
const BoardData = preload("res://scenes/board/board_data.gd")
const PlayerScript = preload("res://scenes/player/player.gd")

@export var move_steps: int = 5

@onready var highlights: TileMapLayer = $"../highlights"
@onready var player: PlayerScript = $"../player_blue"

var board_bounds: Rect2i
var valid_destinations: Array[Vector2i] = []
var tokens: Array = []
var controller_managed: bool = false


func _ready() -> void:
	board_bounds = get_used_rect()
	controller_managed = get_parent().get_node_or_null("GameController") != null
	if not controller_managed:
		tokens = [player]
		move_player_to_cell(player, player.start_cell, false)
		_refresh_destinations()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("mouse_left_click"):
		return

	var clicked_cell: Vector2i = local_to_map(to_local(get_global_mouse_position()))
	if clicked_cell not in valid_destinations:
		return

	if controller_managed:
		destination_selected.emit(clicked_cell)
		return

	var room_id: String = BoardData.get_room_for_door(clicked_cell)
	if room_id != "":
		move_player_to_room(player, room_id, true, true)
	else:
		move_player_to_cell(player, clicked_cell, true, true)

	_refresh_destinations()


func set_controller_managed(enabled: bool) -> void:
	controller_managed = enabled


func register_tokens(new_tokens: Array) -> void:
	tokens = new_tokens


func show_destinations(cells: Array[Vector2i]) -> void:
	valid_destinations = cells.duplicate()
	highlight_destinations(valid_destinations)


func clear_destinations() -> void:
	valid_destinations.clear()
	highlights.clear()


func move_player_to_cell(target_player, cell: Vector2i, emit_move: bool = true, animate: bool = false) -> bool:
	if not _is_walkable_cell(cell):
		push_warning("Attempted to place player on non-walkable cell: %s" % cell)
		return false

	var path: Array[Vector2i] = []
	if animate:
		path = find_path_for_player(target_player, cell)

	target_player.current_room = ""
	if animate and path.size() > 1 and DisplayServer.get_name() != "headless":
		target_player.current_cell = cell
		_tween_along_path(target_player, path)
	else:
		_cancel_tween(target_player)
		target_player.set_cell(cell, to_global(map_to_local(cell)))

	if emit_move:
		player_moved.emit(target_player, cell, "")
	return true


func move_player_to_room(target_player, room_id: String, emit_move: bool = true, animate: bool = false, door_hint: Vector2i = Vector2i(-1, -1)) -> bool:
	if not BoardData.ROOMS.has(room_id):
		push_warning("Unknown room id: %s" % room_id)
		return false

	var slot: Vector2i = BoardData.get_available_room_slot(room_id, get_occupied_cells(target_player))
	if not _is_room_cell(slot):
		push_warning("Invalid room standing slot %s for room %s" % [slot, room_id])
		return false

	var path: Array[Vector2i] = []
	if animate and door_hint != Vector2i(-1, -1):
		path = find_path_for_player(target_player, door_hint)
		if path.size() > 0:
			path.append(slot)

	target_player.current_room = room_id
	if animate and path.size() > 1 and DisplayServer.get_name() != "headless":
		target_player.current_cell = slot
		_tween_along_path(target_player, path)
	else:
		_cancel_tween(target_player)
		target_player.set_cell(slot, to_global(map_to_local(slot)))
		if animate and DisplayServer.get_name() != "headless":
			_pop_token(target_player)

	if emit_move:
		player_moved.emit(target_player, slot, room_id)
	return true


func _cancel_tween(target_player) -> void:
	if target_player.has_meta("move_tween"):
		var old_tween = target_player.get_meta("move_tween")
		if old_tween is Tween and old_tween.is_valid():
			old_tween.kill()
		target_player.remove_meta("move_tween")


func _tween_along_path(target_player, path: Array[Vector2i]) -> void:
	_cancel_tween(target_player)
	var tween: Tween = create_tween()
	for i in range(1, path.size()):
		var world_pos: Vector2 = to_global(map_to_local(path[i]))
		tween.tween_property(target_player, "global_position", world_pos, STEP_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	target_player.set_meta("move_tween", tween)


func _pop_token(target_player) -> void:
	var target_scale: Vector2 = target_player.scale
	target_player.scale = target_scale * 0.55
	var tween: Tween = create_tween()
	tween.tween_property(target_player, "scale", target_scale, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func find_path_for_player(target_player, dest_cell: Vector2i) -> Array[Vector2i]:
	var origins: Array[Vector2i] = []
	if target_player.current_room != "":
		origins = BoardData.get_room_doors(target_player.current_room)
	else:
		origins = [target_player.current_cell]

	var queue: Array[Vector2i] = []
	var parents: Dictionary = {}
	var dirs: Array[Vector2i] = [
		Vector2i(0, -1),
		Vector2i(0, 1),
		Vector2i(1, 0),
		Vector2i(-1, 0),
	]

	for origin in origins:
		parents[origin] = origin
		queue.append(origin)

	var found: bool = false
	while queue.size() > 0:
		var cell: Vector2i = queue.pop_front()
		if cell == dest_cell:
			found = true
			break
		for d in dirs:
			var nb: Vector2i = cell + d
			if parents.has(nb) or not _is_walkable_cell(nb):
				continue
			parents[nb] = cell
			queue.append(nb)

	var path: Array[Vector2i] = []
	if not found:
		return path

	var cur: Vector2i = dest_cell
	while true:
		path.push_front(cur)
		if parents[cur] == cur:
			break
		cur = parents[cur]
	return path


func can_use_secret_passage(target_player) -> bool:
	return get_secret_passage_target(target_player) != ""


func get_secret_passage_target(target_player) -> String:
	if target_player.current_room == "":
		return ""
	return BoardData.get_secret_passage_target(target_player.current_room)


func use_secret_passage(target_player, emit_move: bool = true, animate: bool = false) -> bool:
	var target_room: String = get_secret_passage_target(target_player)
	if target_room == "":
		return false
	return move_player_to_room(target_player, target_room, emit_move, animate)


func get_occupied_cells(exclude_player = null) -> Array[Vector2i]:
	var occupied: Array[Vector2i] = []
	for token in tokens:
		if token == null or token == exclude_player:
			continue
		occupied.append(token.current_cell)
	return occupied


func _refresh_destinations() -> void:
	valid_destinations = generate_destinations_for_player(player, move_steps)
	highlight_destinations(valid_destinations)


func highlight_destinations(cells: Array[Vector2i]) -> void:
	highlights.clear()
	for cell in cells:
		highlights.set_cell(cell, HIGHLIGHT_SOURCE_ID, Vector2i.ZERO)


func generate_destinations_for_player(target_player, steps: int) -> Array[Vector2i]:
	if target_player.current_room != "":
		var doors: Array[Vector2i] = BoardData.get_room_doors(target_player.current_room)
		return generate_destinations_from_origins(doors, steps)
	return generate_destinations_from_origins([target_player.current_cell], steps)


func generate_destinations(start: Vector2i, steps: int) -> Array[Vector2i]:
	return generate_destinations_from_origins([start], steps)


func generate_destinations_from_origins(origins: Array[Vector2i], steps: int) -> Array[Vector2i]:
	var queue: Array[Dictionary] = []
	var visited: Dictionary = {}
	var results: Array[Vector2i] = []

	if steps <= 0:
		return results

	var dirs: Array[Vector2i] = [
		Vector2i(0, -1),
		Vector2i(0, 1),
		Vector2i(1, 0),
		Vector2i(-1, 0),
	]

	for origin in origins:
		visited[origin] = true

	for origin in origins:
		for d in dirs:
			var nb: Vector2i = origin + d
			if visited.has(nb) or not _is_walkable_cell(nb):
				continue
			visited[nb] = true
			queue.append({"cell": nb, "depth": 1})

	while queue.size() > 0:
		var item: Dictionary = queue.pop_front()
		var cell: Vector2i = item["cell"]
		var depth: int = item["depth"]

		var td: TileData = get_cell_tile_data(cell)
		if td != null and td.get_custom_data("is_door"):
			if depth <= steps:
				results.append(cell)
			continue

		if depth == steps:
			results.append(cell)
			continue

		for d in dirs:
			var nb: Vector2i = cell + d
			if visited.has(nb) or not _is_walkable_cell(nb):
				continue
			visited[nb] = true
			queue.append({"cell": nb, "depth": depth + 1})

	return results


func _is_walkable_cell(cell: Vector2i) -> bool:
	if not board_bounds.has_point(cell):
		return false
	var td: TileData = get_cell_tile_data(cell)
	return td != null and bool(td.get_custom_data("is_walkable"))


func _is_room_cell(cell: Vector2i) -> bool:
	if not board_bounds.has_point(cell):
		return false
	var td: TileData = get_cell_tile_data(cell)
	return td != null and bool(td.get_custom_data("is_room"))
