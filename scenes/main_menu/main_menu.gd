extends Control


func _on_start_pressed() -> void:
	var net = get_node_or_null("/root/NetworkManager")
	if net != null:
		net.set_pass_and_play()
	get_tree().change_scene_to_file("res://scenes/board/board.tscn")


func _on_multiplayer_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/lobby/lobby.tscn")


func _on_exit_pressed() -> void:
	get_tree().quit()
