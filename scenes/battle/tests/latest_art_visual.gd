extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	for number in range(1,5):
		var path := "res://scenes/battle/battle_level_%d_art.tscn" % number if number<4 else "res://scenes/battle/battle_level_4.tscn"
		var b: Node2D = load(path).instantiate()
		root.add_child(b)
		current_scene = b
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/latest-level%d.png" % number)
		b.queue_free()
		await process_frame
	print("LATEST_ART_VISUAL saved 4 actual engine screenshots")
	quit()
