extends Control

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

const MENU_BG_TEX: Texture2D = preload("res://data/menu/main_menu_bg.webp")

var net = null
var name_input: LineEdit
var ip_input: LineEdit
var port_spin: SpinBox
var host_btn: Button
var join_btn: Button
var leave_btn: Button
var status_label: Label
var player_list: VBoxContainer
var char_buttons: Dictionary = {}
var start_btn: Button
var back_btn: Button


func _ready() -> void:
	net = get_node_or_null("/root/NetworkManager")
	_build_ui()
	if net != null:
		net.lobby_updated.connect(_on_lobby_updated)
		net.connection_status_changed.connect(_on_status_changed)
		net.lobby_error.connect(_on_lobby_error)
		net.game_starting.connect(_on_game_starting)
		net.server_disconnected.connect(_on_server_disconnected)
		net.connection_failed.connect(_on_connection_failed)
		_refresh_lobby(net.lobby_players)
	else:
		status_label.text = "NetworkManager autoload not found."


func _exit_tree() -> void:
	if net == null:
		return
	if net.lobby_updated.is_connected(_on_lobby_updated):
		net.lobby_updated.disconnect(_on_lobby_updated)
	if net.connection_status_changed.is_connected(_on_status_changed):
		net.connection_status_changed.disconnect(_on_status_changed)
	if net.lobby_error.is_connected(_on_lobby_error):
		net.lobby_error.disconnect(_on_lobby_error)
	if net.game_starting.is_connected(_on_game_starting):
		net.game_starting.disconnect(_on_game_starting)
	if net.server_disconnected.is_connected(_on_server_disconnected):
		net.server_disconnected.disconnect(_on_server_disconnected)
	if net.connection_failed.is_connected(_on_connection_failed):
		net.connection_failed.disconnect(_on_connection_failed)


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.texture = MENU_BG_TEX
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.modulate = Color(0.35, 0.35, 0.38)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 560)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.10, 0.14, 0.94)
	sb.border_color = Color(0.55, 0.58, 0.70, 0.92)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 12)
	panel.add_child(root_col)

	var title := Label.new()
	title.text = "Cluedo — Online Lobby"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	root_col.add_child(title)

	# Connection controls
	var conn_row := HBoxContainer.new()
	conn_row.add_theme_constant_override("separation", 8)
	root_col.add_child(conn_row)

	var name_lbl := Label.new()
	name_lbl.text = "Name:"
	conn_row.add_child(name_lbl)

	name_input = LineEdit.new()
	name_input.text = "Detective"
	name_input.max_length = 20
	name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_input.text_submitted.connect(func(_t): _apply_name())
	conn_row.add_child(name_input)

	var ip_lbl := Label.new()
	ip_lbl.text = "IP:"
	conn_row.add_child(ip_lbl)

	ip_input = LineEdit.new()
	ip_input.text = "127.0.0.1"
	ip_input.custom_minimum_size.x = 128
	conn_row.add_child(ip_input)

	var port_lbl := Label.new()
	port_lbl.text = "Port:"
	conn_row.add_child(port_lbl)

	port_spin = SpinBox.new()
	port_spin.min_value = 1024
	port_spin.max_value = 65535
	port_spin.value = 7777
	port_spin.custom_minimum_size.x = 84
	conn_row.add_child(port_spin)

	# Host / Join / Leave row
	var net_btn_row := HBoxContainer.new()
	net_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	net_btn_row.add_theme_constant_override("separation", 12)
	root_col.add_child(net_btn_row)

	host_btn = _make_btn("Host Game", 140)
	host_btn.pressed.connect(_on_host_pressed)
	net_btn_row.add_child(host_btn)

	join_btn = _make_btn("Join Game", 140)
	join_btn.pressed.connect(_on_join_pressed)
	net_btn_row.add_child(join_btn)

	leave_btn = _make_btn("Leave", 110)
	leave_btn.disabled = true
	leave_btn.pressed.connect(_on_leave_pressed)
	net_btn_row.add_child(leave_btn)

	status_label = Label.new()
	status_label.text = "Host a room or enter an IP address to join."
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_color_override("font_color", Color(0.86, 0.88, 0.94))
	root_col.add_child(status_label)

	var sep1 := HSeparator.new()
	root_col.add_child(sep1)

	# Character picker
	var pick_lbl := Label.new()
	pick_lbl.text = "Choose Your Suspect:"
	pick_lbl.add_theme_font_size_override("font_size", 16)
	root_col.add_child(pick_lbl)

	var char_grid := GridContainer.new()
	char_grid.columns = 3
	char_grid.add_theme_constant_override("h_separation", 8)
	char_grid.add_theme_constant_override("v_separation", 8)
	root_col.add_child(char_grid)

	for cid in ["scarlet", "mustard", "white", "green", "peacock", "plum"]:
		var btn := _make_btn(CHARACTER_NAMES[cid], 190)
		btn.custom_minimum_size.y = 36
		btn.disabled = true
		var swatch := ColorRect.new()
		swatch.color = CHARACTER_COLORS[cid]
		swatch.custom_minimum_size = Vector2(10, 22)
		swatch.position = Vector2(6, 7)
		swatch.size = Vector2(10, 22)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(swatch)
		btn.pressed.connect(func(): _on_character_selected(cid))
		char_grid.add_child(btn)
		char_buttons[cid] = btn

	var sep2 := HSeparator.new()
	root_col.add_child(sep2)

	# Connected player roster
	var roster_lbl := Label.new()
	roster_lbl.text = "Players in Lobby (2–6):"
	roster_lbl.add_theme_font_size_override("font_size", 16)
	root_col.add_child(roster_lbl)

	var list_panel := PanelContainer.new()
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list_sb := StyleBoxFlat.new()
	list_sb.bg_color = Color(0.06, 0.07, 0.10, 0.85)
	list_sb.border_color = Color(0.32, 0.35, 0.44, 0.8)
	list_sb.set_border_width_all(1)
	list_sb.set_corner_radius_all(8)
	list_sb.content_margin_left = 12
	list_sb.content_margin_right = 12
	list_sb.content_margin_top = 8
	list_sb.content_margin_bottom = 8
	list_panel.add_theme_stylebox_override("panel", list_sb)
	root_col.add_child(list_panel)

	player_list = VBoxContainer.new()
	player_list.add_theme_constant_override("separation", 6)
	list_panel.add_child(player_list)

	# Bottom actions
	var bottom_row := HBoxContainer.new()
	bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_row.add_theme_constant_override("separation", 16)
	root_col.add_child(bottom_row)

	start_btn = _make_btn("Start Online Game", 190)
	start_btn.custom_minimum_size.y = 38
	start_btn.disabled = true
	start_btn.pressed.connect(_on_start_pressed)
	bottom_row.add_child(start_btn)

	back_btn = _make_btn("Back to Menu", 150)
	back_btn.custom_minimum_size.y = 38
	back_btn.pressed.connect(_on_back_pressed)
	bottom_row.add_child(back_btn)


func _make_btn(text: String, min_w: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.x = min_w
	btn.focus_mode = Control.FOCUS_NONE
	return btn


func _apply_name() -> void:
	if net != null:
		net.request_set_name(name_input.text)


func _on_host_pressed() -> void:
	if net == null:
		return
	var err: Error = net.host_game(int(port_spin.value), name_input.text)
	if err == OK:
		_set_connected_controls(true)


func _on_join_pressed() -> void:
	if net == null:
		return
	var err: Error = net.join_game(ip_input.text, int(port_spin.value), name_input.text)
	if err == OK:
		_set_connected_controls(true)


func _on_leave_pressed() -> void:
	if net == null:
		return
	net.disconnect_network()
	_set_connected_controls(false)
	status_label.text = "Left lobby."
	_refresh_lobby({})


func _on_character_selected(cid: String) -> void:
	if net == null:
		return
	net.request_set_name(name_input.text)
	net.request_select_character(cid)


func _on_start_pressed() -> void:
	if net == null:
		return
	net.request_set_name(name_input.text)
	net.host_start_game()


func _on_back_pressed() -> void:
	if net != null:
		net.disconnect_network()
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func _set_connected_controls(connected: bool) -> void:
	host_btn.disabled = connected
	join_btn.disabled = connected
	ip_input.editable = not connected
	port_spin.editable = not connected
	leave_btn.disabled = not connected


func _on_lobby_updated(players_snapshot: Dictionary) -> void:
	_refresh_lobby(players_snapshot)


func _on_status_changed(text: String, _connected: bool) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96))


func _on_lobby_error(text: String) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", Color(0.96, 0.45, 0.45))


func _on_connection_failed() -> void:
	_set_connected_controls(false)
	_refresh_lobby({})


func _on_server_disconnected() -> void:
	_set_connected_controls(false)
	_refresh_lobby({})


func _on_game_starting(_roster: Array) -> void:
	get_tree().change_scene_to_file("res://scenes/board/board.tscn")


func _refresh_lobby(players_snapshot: Dictionary) -> void:
	for child in player_list.get_children():
		player_list.remove_child(child)
		child.queue_free()

	var online: bool = net != null and net.is_online()
	_set_connected_controls(online)

	var claimed_by: Dictionary = {}
	var my_id: int = net.get_local_peer_id() if online else -1
	for pid in players_snapshot.keys():
		var info: Dictionary = players_snapshot[pid]
		var cid: String = str(info.get("character_id", ""))
		if cid != "":
			claimed_by[cid] = int(pid)

	# Update character picker
	for cid in char_buttons.keys():
		var btn: Button = char_buttons[cid]
		var base_name: String = CHARACTER_NAMES.get(cid, cid)
		if not online:
			btn.disabled = true
			btn.text = base_name
		elif claimed_by.has(cid):
			var owner_pid: int = int(claimed_by[cid])
			if owner_pid == my_id:
				btn.disabled = false
				btn.text = "✓ %s" % base_name
			else:
				btn.disabled = true
				btn.text = "%s (Taken)" % base_name
		else:
			btn.disabled = false
			btn.text = base_name

	# Render player rows sorted by peer id (host first)
	var peer_ids: Array = players_snapshot.keys()
	peer_ids.sort()
	if peer_ids.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No players connected yet."
		empty_lbl.add_theme_color_override("font_color", Color(0.65, 0.68, 0.76))
		player_list.add_child(empty_lbl)
	else:
		for pid in peer_ids:
			var info: Dictionary = players_snapshot[pid]
			var pname: String = str(info.get("name", "Player"))
			var cid: String = str(info.get("character_id", ""))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)

			var swatch := ColorRect.new()
			swatch.custom_minimum_size = Vector2(14, 14)
			swatch.color = CHARACTER_COLORS.get(cid, Color.GRAY)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(swatch)

			var tags: Array[String] = []
			if int(pid) == 1:
				tags.append("Host")
			if int(pid) == my_id:
				tags.append("You")
			var suffix: String = (" [%s]" % ", ".join(tags)) if not tags.is_empty() else ""

			var lbl := Label.new()
			lbl.text = "%s — %s%s" % [pname, CHARACTER_NAMES.get(cid, cid), suffix]
			row.add_child(lbl)
			player_list.add_child(row)

	var can_start: bool = online and net.is_host() and players_snapshot.size() >= 2
	start_btn.disabled = not can_start
	if online and not net.is_host():
		start_btn.text = "Waiting for Host..."
	else:
		start_btn.text = "Start Online Game"
