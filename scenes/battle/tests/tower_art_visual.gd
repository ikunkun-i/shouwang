extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var battle: Node2D = load("res://scenes/battle/battle_level_4.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	for point in battle.view.road:
		if battle.build.place_fixture(point,TowerData.make("B")) != null: break
	for point in battle.view.road:
		if battle.build.place_fixture(point,TowerData.make("D")) != null: break
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/tower-level4.png")
	print("TOWER_ART_VISUAL saved /tmp/tower-level4.png")
	quit()
