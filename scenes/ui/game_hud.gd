extends CanvasLayer

const BoardData = preload("res://scenes/board/board_data.gd")
const DeckManager = preload("res://scenes/card/deck_manager.gd")

const NOTEPAD_MARKS: Array[String] = ["", "✓", "✗", "?"]
const NOTEPAD_COLORS: Array[Color] = [
	Color(0.88, 0.88, 0.90),
	Color(0.35, 0.90, 0.45),
	Color(0.95, 0.38, 0.38),
	Color(0.98, 0.80, 0.30),
]

@onready var gc = $"../GameController"
@onready var sfx = get_parent().get_node_or_null("SFXManager")
@onready var camera = get_parent().get_node_or_null("Camera2D")

# Top bar widgets
var active_swatch: ColorRect
var active_name_label: Label
var location_label: Label
var status_label: Label
var dice_label: Label

# Bottom bar widgets
var cards_button: Button
var notepad_button: Button
var sfx_button: Button
var reset_view_button: Button
var roll_button: Button
var passage_button: Button
var stay_button: Button
var suggest_button: Button
var skip_button: Button
var accuse_button: Button
var end_turn_button: Button

# Overlays & modals
var turn_curtain: PanelContainer
var turn_curtain_title: Label
var turn_curtain_player: Label
var turn_curtain_info: Label
var turn_curtain_setup_row: HBoxContainer
var turn_curtain_count_label: Label
var turn_curtain_ready_btn: Button

var hand_panel: PanelContainer
var hand_grid: GridContainer

var notepad_panel: PanelContainer
var notepad_buttons: Dictionary = {} # card_id -> Button

var suggest_dialog: PanelContainer
var suggest_room_label: Label
var suggest_char_option: OptionButton
var suggest_weapon_option: OptionButton

var accuse_dialog: PanelContainer
var accuse_char_option: OptionButton
var accuse_weapon_option: OptionButton
var accuse_room_option: OptionButton

var disprove_overlay: PanelContainer
var disprove_title: Label
var disprove_subtitle: Label
var disprove_ready_btn: Button
var disprove_cards_row: HBoxContainer

var reveal_overlay: PanelContainer
var reveal_title: Label
var reveal_body: Label
var reveal_card_box: VBoxContainer
var reveal_card_tex: TextureRect
var reveal_card_label: Label
var reveal_action_btn: Button

var gameover_overlay: PanelContainer
var gameover_title: Label
var gameover_subtitle: Label
var gameover_envelope_row: HBoxContainer
var gameover_count_row: HBoxContainer
var gameover_count_label: Label
var gameover_replay_btn: Button

var net = null

# State
var notepads: Dictionary = {} # player_id -> { card_id -> int (0..3) }
var pending_disprover = null
var pending_disprove_matches: Array = []
var pending_disprove_suggestion: Dictionary = {}
var pending_reveal_disprover = null
var pending_reveal_card = null
var reveal_is_unlocked: bool = false
var selected_player_count: int = 3
var has_started_first_turn: bool = false
var last_status_text: String = ""


func _ready() -> void:
	layer = 10
	net = get_node_or_null("/root/NetworkManager")
	selected_player_count = gc.default_player_count
	_build_ui()
	_connect_signals()
	_refresh_all()


func _exit_tree() -> void:
	if net != null and net.server_disconnected.is_connected(_on_server_disconnected):
		net.server_disconnected.disconnect(_on_server_disconnected)


func _connect_signals() -> void:
	gc.phase_changed.connect(_on_phase_changed)
	gc.turn_started.connect(_on_turn_started)
	gc.dice_rolled.connect(_on_dice_rolled)
	gc.disprove_prompted.connect(_on_disprove_prompted)
	gc.disprove_waiting.connect(_on_disprove_waiting)
	gc.suggestion_disproved.connect(_on_suggestion_disproved)
	gc.suggestion_disproved_public.connect(_on_suggestion_disproved_public)
	gc.accusation_result.connect(_on_accusation_result)
	gc.game_over.connect(_on_game_over)
	gc.status_message.connect(_on_status_message)
	if net != null:
		net.server_disconnected.connect(_on_server_disconnected)


func _make_panel_style(bg: Color = Color(0.10, 0.11, 0.15, 0.94), border: Color = Color(0.45, 0.48, 0.58, 0.9), radius: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _make_bar_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.13, 0.92)
	sb.border_color = Color(0.35, 0.38, 0.48, 0.85)
	sb.set_border_width_all(1)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _make_button(text: String, min_w: float = 0.0) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	if min_w > 0.0:
		btn.custom_minimum_size.x = min_w
	return btn


func _create_centered_modal(parent: Control, min_size: Vector2) -> PanelContainer:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.58)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false
	parent.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	panel.add_theme_stylebox_override("panel", _make_panel_style())
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	panel.set_meta("backdrop", backdrop)
	return panel


func _set_modal_visible(panel: PanelContainer, is_visible: bool) -> void:
	var backdrop: Control = panel.get_meta("backdrop", null)
	if backdrop != null:
		backdrop.visible = is_visible
	panel.visible = is_visible


func _build_ui() -> void:
	var root_ctrl := Control.new()
	root_ctrl.name = "Root"
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_ctrl)

	_build_top_bar(root_ctrl)
	_build_bottom_bar(root_ctrl)
	_build_hand_panel(root_ctrl)
	_build_notepad_panel(root_ctrl)
	_build_suggest_dialog(root_ctrl)
	_build_accuse_dialog(root_ctrl)
	_build_turn_curtain(root_ctrl)
	_build_disprove_overlay(root_ctrl)
	_build_reveal_overlay(root_ctrl)
	_build_gameover_overlay(root_ctrl)


func _build_top_bar(parent: Control) -> void:
	var bar := PanelContainer.new()
	bar.name = "TopBar"
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_bottom = 50
	bar.add_theme_stylebox_override("panel", _make_bar_style())
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	bar.add_child(row)

	active_swatch = ColorRect.new()
	active_swatch.custom_minimum_size = Vector2(18, 18)
	active_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(active_swatch)

	var info_col := VBoxContainer.new()
	info_col.add_theme_constant_override("separation", -2)
	row.add_child(info_col)

	active_name_label = Label.new()
	active_name_label.text = "Cluedo"
	active_name_label.add_theme_font_size_override("font_size", 14)
	info_col.add_child(active_name_label)

	location_label = Label.new()
	location_label.text = "Setting up..."
	location_label.add_theme_font_size_override("font_size", 11)
	location_label.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	info_col.add_child(location_label)

	status_label = Label.new()
	status_label.text = ""
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.clip_text = true
	status_label.add_theme_font_size_override("font_size", 13)
	status_label.add_theme_color_override("font_color", Color(0.96, 0.90, 0.70))
	row.add_child(status_label)

	dice_label = Label.new()
	dice_label.text = "Dice: -"
	dice_label.custom_minimum_size = Vector2(105, 0)
	dice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dice_label.add_theme_font_size_override("font_size", 14)
	row.add_child(dice_label)


func _build_bottom_bar(parent: Control) -> void:
	var bar := PanelContainer.new()
	bar.name = "BottomBar"
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -52
	bar.add_theme_stylebox_override("panel", _make_bar_style())
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)

	cards_button = _make_button("Cards")
	cards_button.pressed.connect(_on_cards_toggled)
	row.add_child(cards_button)

	notepad_button = _make_button("Notepad")
	notepad_button.pressed.connect(_on_notepad_toggled)
	row.add_child(notepad_button)

	sfx_button = _make_button("SFX")
	sfx_button.pressed.connect(_on_sfx_toggled)
	row.add_child(sfx_button)

	reset_view_button = _make_button("Reset View")
	reset_view_button.pressed.connect(_on_reset_view_pressed)
	row.add_child(reset_view_button)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	roll_button = _make_button("Roll Dice")
	roll_button.pressed.connect(_on_roll_pressed)
	row.add_child(roll_button)

	passage_button = _make_button("Passage")
	passage_button.pressed.connect(_on_passage_pressed)
	row.add_child(passage_button)

	stay_button = _make_button("Stay & Suggest")
	stay_button.pressed.connect(_on_stay_pressed)
	row.add_child(stay_button)

	suggest_button = _make_button("Suggest")
	suggest_button.pressed.connect(_on_suggest_open_pressed)
	row.add_child(suggest_button)

	skip_button = _make_button("Skip")
	skip_button.pressed.connect(_on_skip_pressed)
	row.add_child(skip_button)

	accuse_button = _make_button("Accuse")
	accuse_button.pressed.connect(_on_accuse_open_pressed)
	row.add_child(accuse_button)

	end_turn_button = _make_button("End Turn")
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	row.add_child(end_turn_button)


func _build_hand_panel(parent: Control) -> void:
	hand_panel = PanelContainer.new()
	hand_panel.name = "HandPanel"
	hand_panel.anchor_left = 0.0
	hand_panel.anchor_right = 1.0
	hand_panel.anchor_top = 1.0
	hand_panel.anchor_bottom = 1.0
	hand_panel.offset_left = 14
	hand_panel.offset_right = -14
	hand_panel.offset_top = -238
	hand_panel.offset_bottom = -60
	hand_panel.add_theme_stylebox_override("panel", _make_panel_style())
	hand_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	hand_panel.visible = false
	parent.add_child(hand_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	hand_panel.add_child(col)

	var header := HBoxContainer.new()
	col.add_child(header)

	var title := Label.new()
	title.text = "Your Cards (private)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	header.add_child(title)

	var close_btn := _make_button("Close")
	close_btn.pressed.connect(func(): hand_panel.visible = false)
	header.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)

	hand_grid = GridContainer.new()
	hand_grid.columns = 6
	hand_grid.add_theme_constant_override("h_separation", 8)
	hand_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(hand_grid)


func _build_notepad_panel(parent: Control) -> void:
	notepad_panel = PanelContainer.new()
	notepad_panel.name = "NotepadPanel"
	notepad_panel.anchor_left = 0.5
	notepad_panel.anchor_right = 0.5
	notepad_panel.anchor_top = 0.5
	notepad_panel.anchor_bottom = 0.5
	notepad_panel.offset_left = -330
	notepad_panel.offset_right = 330
	notepad_panel.offset_top = -230
	notepad_panel.offset_bottom = 220
	notepad_panel.add_theme_stylebox_override("panel", _make_panel_style())
	notepad_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	notepad_panel.visible = false
	parent.add_child(notepad_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	notepad_panel.add_child(col)

	var header := HBoxContainer.new()
	col.add_child(header)

	var title := Label.new()
	title.text = "Detective Notepad — click to cycle: blank / ✓ seen / ✗ ruled out / ? maybe"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 13)
	header.add_child(title)

	var close_btn := _make_button("Close")
	close_btn.pressed.connect(func(): notepad_panel.visible = false)
	header.add_child(close_btn)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 12)
	col.add_child(columns)

	_add_notepad_column(columns, "Suspects", DeckManager.CHARACTER_DEFINITIONS)
	_add_notepad_column(columns, "Weapons", DeckManager.WEAPON_DEFINITIONS)
	_add_notepad_column(columns, "Rooms", DeckManager.ROOM_DEFINITIONS)


func _add_notepad_column(parent: Control, heading: String, defs: Array[Dictionary]) -> void:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)

	var label := Label.new()
	label.text = heading
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.96, 0.88, 0.62))
	box.add_child(label)

	for entry in defs:
		var card_id: String = entry["id"]
		var btn := _make_button(entry["display_name"])
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func(): _cycle_notepad_mark(card_id))
		btn.set_meta("display_name", entry["display_name"])
		box.add_child(btn)
		notepad_buttons[card_id] = btn


func _build_suggest_dialog(parent: Control) -> void:
	suggest_dialog = _create_centered_modal(parent, Vector2(360, 220))
	suggest_dialog.name = "SuggestDialog"

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	suggest_dialog.add_child(col)

	var title := Label.new()
	title.text = "Make a Suggestion"
	title.add_theme_font_size_override("font_size", 18)
	col.add_child(title)

	suggest_room_label = Label.new()
	suggest_room_label.add_theme_color_override("font_color", Color(0.96, 0.88, 0.62))
	col.add_child(suggest_room_label)

	suggest_char_option = _add_labeled_option(col, "Suspect:", DeckManager.CHARACTER_DEFINITIONS)
	suggest_weapon_option = _add_labeled_option(col, "Weapon:", DeckManager.WEAPON_DEFINITIONS)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	col.add_child(btn_row)

	var cancel_btn := _make_button("Cancel")
	cancel_btn.pressed.connect(func(): _set_modal_visible(suggest_dialog, false))
	btn_row.add_child(cancel_btn)

	var submit_btn := _make_button("Suggest")
	submit_btn.pressed.connect(_on_suggest_submit)
	btn_row.add_child(submit_btn)


func _build_accuse_dialog(parent: Control) -> void:
	accuse_dialog = _create_centered_modal(parent, Vector2(380, 260))
	accuse_dialog.name = "AccuseDialog"

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	accuse_dialog.add_child(col)

	var title := Label.new()
	title.text = "Make Final Accusation"
	title.add_theme_font_size_override("font_size", 18)
	col.add_child(title)

	var warn := Label.new()
	warn.text = "Warning: A wrong accusation eliminates you from winning!"
	warn.add_theme_font_size_override("font_size", 12)
	warn.add_theme_color_override("font_color", Color(0.98, 0.50, 0.45))
	col.add_child(warn)

	accuse_char_option = _add_labeled_option(col, "Suspect:", DeckManager.CHARACTER_DEFINITIONS)
	accuse_weapon_option = _add_labeled_option(col, "Weapon:", DeckManager.WEAPON_DEFINITIONS)
	accuse_room_option = _add_labeled_option(col, "Room:", DeckManager.ROOM_DEFINITIONS)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	col.add_child(btn_row)

	var cancel_btn := _make_button("Cancel")
	cancel_btn.pressed.connect(func(): _set_modal_visible(accuse_dialog, false))
	btn_row.add_child(cancel_btn)

	var submit_btn := _make_button("Accuse!")
	submit_btn.pressed.connect(_on_accuse_submit)
	btn_row.add_child(submit_btn)


func _add_labeled_option(parent: Control, label_text: String, defs: Array[Dictionary]) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size.x = 76
	row.add_child(lbl)

	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(defs.size()):
		opt.add_item(defs[i]["display_name"], i)
		opt.set_item_metadata(i, defs[i]["id"])
	row.add_child(opt)
	return opt


func _build_turn_curtain(parent: Control) -> void:
	turn_curtain = _create_centered_modal(parent, Vector2(400, 220))
	turn_curtain.name = "TurnCurtain"

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 12)
	turn_curtain.add_child(col)

	turn_curtain_title = Label.new()
	turn_curtain_title.text = "Pass device to"
	turn_curtain_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_curtain_title.add_theme_font_size_override("font_size", 15)
	turn_curtain_title.add_theme_color_override("font_color", Color(0.80, 0.82, 0.88))
	col.add_child(turn_curtain_title)

	turn_curtain_player = Label.new()
	turn_curtain_player.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_curtain_player.add_theme_font_size_override("font_size", 28)
	col.add_child(turn_curtain_player)

	turn_curtain_info = Label.new()
	turn_curtain_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_curtain_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	turn_curtain_info.add_theme_font_size_override("font_size", 13)
	col.add_child(turn_curtain_info)

	# Only visible before Turn 1 starts so players can pick 2-6 pass-and-play seats.
	turn_curtain_setup_row = HBoxContainer.new()
	turn_curtain_setup_row.alignment = BoxContainer.ALIGNMENT_CENTER
	turn_curtain_setup_row.add_theme_constant_override("separation", 10)
	col.add_child(turn_curtain_setup_row)

	var minus_btn := _make_button("-", 32)
	minus_btn.pressed.connect(func(): _change_player_count(-1))
	turn_curtain_setup_row.add_child(minus_btn)

	turn_curtain_count_label = Label.new()
	turn_curtain_count_label.text = "Players: %d" % selected_player_count
	turn_curtain_setup_row.add_child(turn_curtain_count_label)

	var plus_btn := _make_button("+", 32)
	plus_btn.pressed.connect(func(): _change_player_count(1))
	turn_curtain_setup_row.add_child(plus_btn)

	turn_curtain_ready_btn = _make_button("Start Turn", 160)
	turn_curtain_ready_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	turn_curtain_ready_btn.pressed.connect(_on_turn_ready_pressed)
	col.add_child(turn_curtain_ready_btn)


func _build_disprove_overlay(parent: Control) -> void:
	disprove_overlay = _create_centered_modal(parent, Vector2(460, 260))
	disprove_overlay.name = "DisproveOverlay"

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 12)
	disprove_overlay.add_child(col)

	disprove_title = Label.new()
	disprove_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	disprove_title.add_theme_font_size_override("font_size", 20)
	col.add_child(disprove_title)

	disprove_subtitle = Label.new()
	disprove_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	disprove_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	disprove_subtitle.add_theme_font_size_override("font_size", 14)
	col.add_child(disprove_subtitle)

	disprove_ready_btn = _make_button("I'm Ready", 150)
	disprove_ready_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	disprove_ready_btn.pressed.connect(_on_disprove_ready_pressed)
	col.add_child(disprove_ready_btn)

	disprove_cards_row = HBoxContainer.new()
	disprove_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	disprove_cards_row.add_theme_constant_override("separation", 10)
	disprove_cards_row.visible = false
	col.add_child(disprove_cards_row)


func _build_reveal_overlay(parent: Control) -> void:
	reveal_overlay = _create_centered_modal(parent, Vector2(390, 270))
	reveal_overlay.name = "RevealOverlay"

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 10)
	reveal_overlay.add_child(col)

	reveal_title = Label.new()
	reveal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reveal_title.add_theme_font_size_override("font_size", 19)
	col.add_child(reveal_title)

	reveal_body = Label.new()
	reveal_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reveal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reveal_body.add_theme_font_size_override("font_size", 14)
	col.add_child(reveal_body)

	reveal_card_box = VBoxContainer.new()
	reveal_card_box.alignment = BoxContainer.ALIGNMENT_CENTER
	reveal_card_box.visible = false
	col.add_child(reveal_card_box)

	reveal_card_tex = TextureRect.new()
	reveal_card_tex.custom_minimum_size = Vector2(96, 128)
	reveal_card_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	reveal_card_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	reveal_card_tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reveal_card_box.add_child(reveal_card_tex)

	reveal_card_label = Label.new()
	reveal_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reveal_card_box.add_child(reveal_card_label)

	reveal_action_btn = _make_button("OK", 150)
	reveal_action_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reveal_action_btn.pressed.connect(_on_reveal_action_pressed)
	col.add_child(reveal_action_btn)


func _build_gameover_overlay(parent: Control) -> void:
	gameover_overlay = _create_centered_modal(parent, Vector2(480, 340))
	gameover_overlay.name = "GameOverOverlay"

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 12)
	gameover_overlay.add_child(col)

	gameover_title = Label.new()
	gameover_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gameover_title.add_theme_font_size_override("font_size", 24)
	col.add_child(gameover_title)

	gameover_subtitle = Label.new()
	gameover_subtitle.text = "Confidential Case File:"
	gameover_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gameover_subtitle.add_theme_color_override("font_color", Color(0.96, 0.88, 0.62))
	col.add_child(gameover_subtitle)

	gameover_envelope_row = HBoxContainer.new()
	gameover_envelope_row.alignment = BoxContainer.ALIGNMENT_CENTER
	gameover_envelope_row.add_theme_constant_override("separation", 16)
	col.add_child(gameover_envelope_row)

	gameover_count_row = HBoxContainer.new()
	gameover_count_row.alignment = BoxContainer.ALIGNMENT_CENTER
	gameover_count_row.add_theme_constant_override("separation", 10)
	col.add_child(gameover_count_row)

	var minus_btn := _make_button("-", 32)
	minus_btn.pressed.connect(func(): _change_player_count(-1))
	gameover_count_row.add_child(minus_btn)

	gameover_count_label = Label.new()
	gameover_count_label.text = "Players: %d" % selected_player_count
	gameover_count_row.add_child(gameover_count_label)

	var plus_btn := _make_button("+", 32)
	plus_btn.pressed.connect(func(): _change_player_count(1))
	gameover_count_row.add_child(plus_btn)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	col.add_child(btn_row)

	gameover_replay_btn = _make_button("Play Again", 130)
	gameover_replay_btn.pressed.connect(_on_play_again_pressed)
	btn_row.add_child(gameover_replay_btn)

	var menu_btn := _make_button("Main Menu", 130)
	menu_btn.pressed.connect(_on_main_menu_pressed)
	btn_row.add_child(menu_btn)


# --- Signal Handlers ---

func _on_phase_changed(_new_phase, _active_player) -> void:
	_refresh_all()


func _on_turn_started(active_player, turn_num: int) -> void:
	if not gc.is_online():
		hand_panel.visible = false
		notepad_panel.visible = false
	_set_modal_visible(suggest_dialog, false)
	_set_modal_visible(accuse_dialog, false)
	if active_player != null:
		dice_label.text = "Dice: -"
		turn_curtain_title.text = "Turn %d — Pass device to" % turn_num
		turn_curtain_player.text = active_player.display_name
		turn_curtain_player.add_theme_color_override("font_color", gc.CHARACTER_COLORS.get(active_player.player_id, Color.WHITE))
		if active_player.current_room != "":
			var rname: String = BoardData.get_room_display_name(active_player.current_room)
			if active_player.was_pulled_into_room:
				turn_curtain_info.text = "You were pulled into the %s. You may stay and suggest!" % rname
			else:
				turn_curtain_info.text = "Currently in the %s." % rname
		else:
			turn_curtain_info.text = "Click Start Turn when you're ready."
	_refresh_all()


func _on_dice_rolled(die1: int, die2: int, total: int) -> void:
	dice_label.text = "Dice: %d+%d=%d" % [die1, die2, total]


func _on_disprove_prompted(disprover, matching_cards: Array, suggestion: Dictionary) -> void:
	if not gc.is_online():
		hand_panel.visible = false
		notepad_panel.visible = false
	_set_modal_visible(suggest_dialog, false)
	_set_modal_visible(accuse_dialog, false)

	pending_disprover = disprover
	pending_disprove_matches = matching_cards
	pending_disprove_suggestion = suggestion

	var suggester_name: String = suggestion["suggester"].display_name
	var char_name: String = gc.CHARACTER_NAMES.get(suggestion["character_id"], suggestion["character_id"])
	var weapon_name: String = suggestion["weapon_id"].replace("_", " ").capitalize()
	var room_name: String = BoardData.get_room_display_name(suggestion["room_id"])

	if gc.is_online():
		disprove_title.text = "Disprove Suggestion"
		disprove_subtitle.text = "%s suggested %s / %s / %s.\nChoose one card to show secretly." % [
			suggester_name, char_name, weapon_name, room_name
		]
		disprove_ready_btn.visible = false
		_populate_disprove_card_buttons()
	else:
		disprove_title.text = "Pass device to %s" % disprover.display_name
		disprove_subtitle.text = "%s suggested %s / %s / %s.\nChoose one card to show privately." % [
			suggester_name, char_name, weapon_name, room_name
		]
		disprove_ready_btn.visible = true
		disprove_cards_row.visible = false
		_clear_children(disprove_cards_row)
	_set_modal_visible(disprove_overlay, true)


func _on_disprove_waiting(disprover) -> void:
	_set_modal_visible(disprove_overlay, false)
	if disprover != null:
		status_label.text = "Waiting for %s to disprove..." % disprover.display_name


func _on_suggestion_disproved(disprover, card) -> void:
	_set_modal_visible(disprove_overlay, false)
	pending_disprover = null
	pending_disprove_matches.clear()
	pending_reveal_disprover = disprover
	pending_reveal_card = card

	var active = gc.get_active_player()
	if disprover == null:
		reveal_is_unlocked = true
		reveal_title.text = "No One Could Disprove"
		reveal_body.text = "None of the other players held a matching card."
		reveal_card_box.visible = false
		reveal_action_btn.text = "OK"
		_set_modal_visible(reveal_overlay, true)
	elif gc.is_online():
		# Online: suggester receives this signal privately, so reveal immediately.
		reveal_is_unlocked = true
		reveal_title.text = "%s showed you:" % disprover.display_name
		reveal_body.text = ""
		reveal_card_tex.texture = card.texture
		reveal_card_label.text = card.display_name
		reveal_card_box.visible = true
		reveal_action_btn.text = "OK"
		_set_modal_visible(reveal_overlay, true)
	else:
		reveal_is_unlocked = false
		reveal_title.text = "Pass back to %s" % (active.display_name if active != null else "Suggester")
		reveal_body.text = "%s has a card to show you secretly." % disprover.display_name
		reveal_card_box.visible = false
		reveal_action_btn.text = "Reveal Card"
		_set_modal_visible(reveal_overlay, true)


func _on_suggestion_disproved_public(disprover) -> void:
	_set_modal_visible(disprove_overlay, false)
	if disprover != null:
		status_label.text = "%s disproved the suggestion." % disprover.display_name


func _on_server_disconnected() -> void:
	if status_label != null:
		status_label.text = "Disconnected from host."
	get_tree().change_scene_to_file("res://scenes/lobby/lobby.tscn")


func _on_accusation_result(accuser, is_correct: bool, _char_id: String, _weapon_id: String, _room_id: String) -> void:
	_set_modal_visible(accuse_dialog, false)
	if not is_correct:
		status_label.text = "%s made a wrong accusation and is eliminated!" % accuser.display_name


func _on_game_over(winner, env: Dictionary) -> void:
	hand_panel.visible = false
	notepad_panel.visible = false
	_set_modal_visible(turn_curtain, false)
	_set_modal_visible(suggest_dialog, false)
	_set_modal_visible(accuse_dialog, false)
	_set_modal_visible(disprove_overlay, false)
	_set_modal_visible(reveal_overlay, false)

	if winner != null:
		gameover_title.text = "%s Wins!" % winner.display_name
		gameover_title.add_theme_color_override("font_color", gc.CHARACTER_COLORS.get(winner.player_id, Color.WHITE))
	else:
		gameover_title.text = "No Winner — All Eliminated!"
		gameover_title.add_theme_color_override("font_color", Color(0.95, 0.45, 0.45))

	_clear_children(gameover_envelope_row)
	for key in ["character", "weapon", "room"]:
		if env.has(key) and env[key] != null:
			gameover_envelope_row.add_child(_create_card_view(env[key]))

	gameover_count_row.visible = not gc.is_online()
	gameover_count_label.text = "Players: %d" % selected_player_count
	gameover_replay_btn.disabled = gc.is_online() and not gc.is_host()
	gameover_replay_btn.text = "Waiting for Host" if (gc.is_online() and not gc.is_host()) else "Play Again"
	_set_modal_visible(gameover_overlay, true)


func _on_status_message(text: String) -> void:
	last_status_text = text
	if status_label != null:
		status_label.text = text


# --- Button Handlers ---

func _change_player_count(delta: int) -> void:
	selected_player_count = clampi(selected_player_count + delta, 2, 6)
	turn_curtain_count_label.text = "Players: %d" % selected_player_count
	gameover_count_label.text = "Players: %d" % selected_player_count


func _on_turn_ready_pressed() -> void:
	if not has_started_first_turn and selected_player_count != gc.players.size():
		notepads.clear()
		gc.default_player_count = selected_player_count
		gc.setup_game()
	has_started_first_turn = true
	gc.begin_turn()


func _on_cards_toggled() -> void:
	_play_click()
	notepad_panel.visible = false
	hand_panel.visible = not hand_panel.visible
	if hand_panel.visible:
		_refresh_hand_view()


func _on_notepad_toggled() -> void:
	_play_click()
	hand_panel.visible = false
	notepad_panel.visible = not notepad_panel.visible
	if notepad_panel.visible:
		_refresh_notepad_view()


func _on_sfx_toggled() -> void:
	if sfx == null or not sfx.has_method("toggle_muted"):
		return
	var is_muted: bool = sfx.toggle_muted()
	sfx_button.text = "Muted" if is_muted else "SFX"
	if not is_muted:
		_play_click()


func _on_reset_view_pressed() -> void:
	_play_click()
	if camera != null and camera.has_method("reset_view"):
		camera.reset_view()


func _play_click() -> void:
	if sfx != null and sfx.has_method("play"):
		sfx.play("click")


func _on_roll_pressed() -> void:
	gc.request_roll_dice()


func _on_passage_pressed() -> void:
	gc.request_use_secret_passage()


func _on_stay_pressed() -> void:
	gc.request_stay_and_suggest()


func _on_suggest_open_pressed() -> void:
	var active = gc.get_active_player()
	if active == null or not gc.can_make_suggestion() or not gc.is_local_players_turn():
		return
	suggest_room_label.text = "Room: %s" % BoardData.get_room_display_name(active.current_room)
	_set_modal_visible(suggest_dialog, true)


func _on_suggest_submit() -> void:
	var char_id: String = suggest_char_option.get_selected_metadata()
	var weapon_id: String = suggest_weapon_option.get_selected_metadata()
	_set_modal_visible(suggest_dialog, false)
	gc.request_make_suggestion(char_id, weapon_id)


func _on_skip_pressed() -> void:
	gc.request_skip_suggestion()


func _on_accuse_open_pressed() -> void:
	if not gc.can_make_accusation() or not gc.is_local_players_turn():
		return
	_set_modal_visible(accuse_dialog, true)


func _on_accuse_submit() -> void:
	var char_id: String = accuse_char_option.get_selected_metadata()
	var weapon_id: String = accuse_weapon_option.get_selected_metadata()
	var room_id: String = accuse_room_option.get_selected_metadata()
	_set_modal_visible(accuse_dialog, false)
	gc.request_make_accusation(char_id, weapon_id, room_id)


func _on_end_turn_pressed() -> void:
	gc.request_end_turn()


func _on_disprove_ready_pressed() -> void:
	disprove_ready_btn.visible = false
	_populate_disprove_card_buttons()


func _populate_disprove_card_buttons() -> void:
	_clear_children(disprove_cards_row)
	for card in pending_disprove_matches:
		var cid: String = str(card.id)
		var btn := _make_card_button(card)
		btn.pressed.connect(func():
			_set_modal_visible(disprove_overlay, false)
			gc.request_submit_disprove(cid)
		)
		disprove_cards_row.add_child(btn)
	disprove_cards_row.visible = true


func _on_reveal_action_pressed() -> void:
	if not reveal_is_unlocked and pending_reveal_card != null:
		reveal_is_unlocked = true
		reveal_title.text = "%s showed you:" % pending_reveal_disprover.display_name
		reveal_body.text = ""
		reveal_card_tex.texture = pending_reveal_card.texture
		reveal_card_label.text = pending_reveal_card.display_name
		reveal_card_box.visible = true
		reveal_action_btn.text = "OK"
		return
	_set_modal_visible(reveal_overlay, false)
	pending_reveal_disprover = null
	pending_reveal_card = null


func _on_play_again_pressed() -> void:
	notepads.clear()
	has_started_first_turn = false
	_set_modal_visible(gameover_overlay, false)
	if gc.is_online():
		gc.request_play_again()
	else:
		gc.default_player_count = selected_player_count
		gc.setup_game()


func _on_main_menu_pressed() -> void:
	if net != null:
		net.disconnect_network()
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


# --- View Refresh Helpers ---

func _refresh_all() -> void:
	if active_name_label == null:
		return

	var online: bool = gc.is_online()
	var is_my_turn: bool = gc.is_local_players_turn()
	var active = gc.get_active_player()
	var local_p = gc.get_local_player()
	if active != null:
		active_swatch.color = gc.CHARACTER_COLORS.get(active.player_id, Color.WHITE)
		var turn_tag: String = " (Your turn)" if (online and is_my_turn) else ""
		active_name_label.text = "%s (T%d)%s" % [active.display_name, gc.turn_number, turn_tag]
		if active.current_room != "":
			location_label.text = BoardData.get_room_display_name(active.current_room)
		else:
			location_label.text = "Corridor %s" % active.current_cell
	else:
		active_name_label.text = "Cluedo"
		location_label.text = "Setting up..."

	if status_label.text == "" and last_status_text != "":
		status_label.text = last_status_text

	# Action button visibility & enablement
	var in_privacy_modal: bool = (not online) and gc.phase in [gc.Phase.TURN_START, gc.Phase.DISPROVE, gc.Phase.GAME_OVER]
	var view_player = local_p if online else active
	cards_button.disabled = in_privacy_modal or view_player == null
	notepad_button.disabled = in_privacy_modal or view_player == null

	roll_button.visible = gc.phase == gc.Phase.ROLL_OR_PASSAGE
	roll_button.disabled = (not gc.can_roll_dice()) or (not is_my_turn)

	var passage_target: String = gc.main_board.get_secret_passage_target(active) if active != null else ""
	passage_button.visible = is_my_turn and gc.can_use_secret_passage()
	passage_button.text = "→ %s" % BoardData.get_room_display_name(passage_target) if passage_target != "" else "Passage"

	stay_button.visible = is_my_turn and gc.can_stay_and_suggest()

	suggest_button.visible = gc.phase == gc.Phase.SUGGEST_OR_ACCUSE
	suggest_button.disabled = (not gc.can_make_suggestion()) or (not is_my_turn)

	skip_button.visible = gc.phase == gc.Phase.SUGGEST_OR_ACCUSE
	skip_button.disabled = (gc.phase != gc.Phase.SUGGEST_OR_ACCUSE) or (not is_my_turn)

	accuse_button.disabled = (not gc.can_make_accusation()) or (not is_my_turn)
	end_turn_button.disabled = (not gc.can_end_turn()) or (not is_my_turn)

	# Turn curtain (pass-and-play only)
	var show_turn_curtain: bool = (not online) and gc.phase == gc.Phase.TURN_START
	turn_curtain_setup_row.visible = not has_started_first_turn
	turn_curtain_count_label.text = "Players: %d" % selected_player_count
	_set_modal_visible(turn_curtain, show_turn_curtain)

	if gc.phase != gc.Phase.GAME_OVER:
		_set_modal_visible(gameover_overlay, false)

	if hand_panel.visible and not in_privacy_modal:
		_refresh_hand_view()
	if notepad_panel.visible and not in_privacy_modal:
		_refresh_notepad_view()


func _refresh_hand_view() -> void:
	_clear_children(hand_grid)
	var target = gc.get_local_player()
	if target == null:
		return
	for card in target.hand:
		hand_grid.add_child(_create_card_view(card))


func _refresh_notepad_view() -> void:
	var target = gc.get_local_player()
	if target == null:
		return
	var notes: Dictionary = _get_notepad_for(target.player_id)
	for card_id in notepad_buttons.keys():
		var btn: Button = notepad_buttons[card_id]
		var state: int = int(notes.get(card_id, 0))
		var mark: String = NOTEPAD_MARKS[state]
		var label_text: String = btn.get_meta("display_name")
		btn.text = ("[ %s ] %s" % [mark, label_text]) if mark != "" else ("[   ] %s" % label_text)
		btn.add_theme_color_override("font_color", NOTEPAD_COLORS[state])


func _cycle_notepad_mark(card_id: String) -> void:
	_play_click()
	var target = gc.get_local_player()
	if target == null:
		return
	var notes: Dictionary = _get_notepad_for(target.player_id)
	notes[card_id] = (int(notes.get(card_id, 0)) + 1) % NOTEPAD_MARKS.size()
	_refresh_notepad_view()


func _get_notepad_for(player_id: String) -> Dictionary:
	if not notepads.has(player_id):
		notepads[player_id] = {}
	return notepads[player_id]


func _create_card_view(card) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(96, 128)
	box.alignment = BoxContainer.ALIGNMENT_CENTER

	var tex_rect := TextureRect.new()
	tex_rect.texture = card.texture
	tex_rect.custom_minimum_size = Vector2(84, 96)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(tex_rect)

	var name_lbl := Label.new()
	name_lbl.text = card.display_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 11)
	name_lbl.clip_text = true
	box.add_child(name_lbl)
	return box


func _make_card_button(card) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(110, 140)
	btn.focus_mode = Control.FOCUS_NONE

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(col)

	var tex_rect := TextureRect.new()
	tex_rect.texture = card.texture
	tex_rect.custom_minimum_size = Vector2(84, 96)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(tex_rect)

	var lbl := Label.new()
	lbl.text = card.display_name
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(lbl)
	return btn


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
