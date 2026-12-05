extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var b := (load("res://scenes/battle/battle_level_4.tscn") as PackedScene).instantiate()
	root.add_child(b)
	current_scene = b
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-level4-art.png")
	b.start()
	await process_frame
	b.director.boss.progress = 450
	b.director.boss.position = b.track.sample(0,450)
	b.director.boss.take_damage(b.director.boss.data.max_health*0.6)
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-level4-boss.png")
	print("LEVEL4_VISUAL saved 2 engine screenshots")
	quit()
