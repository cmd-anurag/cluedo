extends Camera2D

const BOARD_SIZE: Vector2 = Vector2(800.0, 800.0)
const BOARD_CENTER: Vector2 = BOARD_SIZE * 0.5
const ZOOM_SPEED: float = 1.1
const MIN_ZOOM: float = 0.87
const MAX_ZOOM: float = 4.0
const HUD_TOP_PAD: float = 50.0
const HUD_BOTTOM_PAD: float = 52.0
const PAN_MARGIN: float = 64.0

var is_panning: bool = false
var pan_start_position: Vector2 = Vector2.ZERO


func _ready() -> void:
	reset_view()


func reset_view() -> void:
	zoom = Vector2(MIN_ZOOM, MIN_ZOOM)
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = BOARD_SIZE
	var world_view_size: Vector2 = vp_size / zoom
	# Center the 800x800 board neatly between the top and bottom HUD bars.
	var clear_center_y: float = (HUD_TOP_PAD + (vp_size.y - HUD_BOTTOM_PAD)) * 0.5
	var offset_y: float = (clear_center_y - vp_size.y * 0.5) / zoom.y
	position = BOARD_CENTER - world_view_size * 0.5 - Vector2(0.0, offset_y)
	_clamp_to_bounds()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("scroll_up"):
		zoom_at_mouse(ZOOM_SPEED)
	elif event.is_action_pressed("scroll_down"):
		zoom_at_mouse(1.0 / ZOOM_SPEED)
	elif event.is_action_pressed("middle_click"):
		is_panning = true
		pan_start_position = get_viewport().get_mouse_position()
	elif event.is_action_released("middle_click"):
		is_panning = false
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		reset_view()


func zoom_at_mouse(scale_factor: float) -> void:
	var mouse_world_pos_before: Vector2 = get_global_mouse_position()
	var new_zoom: Vector2 = zoom * scale_factor
	zoom = clamp(new_zoom, Vector2(MIN_ZOOM, MIN_ZOOM), Vector2(MAX_ZOOM, MAX_ZOOM))
	var mouse_world_pos_after: Vector2 = get_global_mouse_position()
	position += mouse_world_pos_before - mouse_world_pos_after
	_clamp_to_bounds()


func mouse_panning_handler(panning: bool) -> void:
	if not panning:
		return
	var current_mouse_position: Vector2 = get_viewport().get_mouse_position()
	var screen_delta: Vector2 = current_mouse_position - pan_start_position
	var canvas_transform: Transform2D = get_viewport().get_canvas_transform()
	var world_delta: Vector2 = canvas_transform.affine_inverse().basis_xform(screen_delta)
	position -= world_delta
	pan_start_position = current_mouse_position
	_clamp_to_bounds()


func _clamp_to_bounds() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return
	var world_view_size: Vector2 = vp_size / zoom

	var min_x: float = -PAN_MARGIN
	var max_x: float = BOARD_SIZE.x + PAN_MARGIN - world_view_size.x
	var min_y: float = -PAN_MARGIN - HUD_TOP_PAD / zoom.y
	var max_y: float = BOARD_SIZE.y + PAN_MARGIN + HUD_BOTTOM_PAD / zoom.y - world_view_size.y

	if min_x > max_x:
		position.x = (BOARD_SIZE.x - world_view_size.x) * 0.5
	else:
		position.x = clampf(position.x, min_x, max_x)

	if min_y > max_y:
		var clear_center_y: float = (HUD_TOP_PAD + (vp_size.y - HUD_BOTTOM_PAD)) * 0.5
		var offset_y: float = (clear_center_y - vp_size.y * 0.5) / zoom.y
		position.y = BOARD_CENTER.y - world_view_size.y * 0.5 - offset_y
	else:
		position.y = clampf(position.y, min_y, max_y)


func _process(_delta: float) -> void:
	mouse_panning_handler(is_panning)
