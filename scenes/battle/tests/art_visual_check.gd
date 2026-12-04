extends SceneTree
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var battle: Node2D = load("res://scenes/battle/battle_level_1_art.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-art-ready.png")
	battle.director.start()
	await create_timer(4).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-art-combat.png")
	battle.restart(false)
	await process_frame
	battle = current_scene
	battle.placement_mode = true
	Input.warp_mouse(battle.battlefield.to_global(Vector2(390,-60)))
	await process_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	battle._unhandled_input(click)
	if battle.build.towers.size()!=1:
		failures+=1
		push_error("美术版点击未对齐逻辑塔位")
	battle._unhandled_input(click)
	if battle.build.towers.size()!=1 or battle.build.placement_result.reason!=&"occupied":
		failures+=1
		push_error("美术版占用判定异常")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-art-placement.png")
	print("ART_VISUAL failures=%d" % failures)
	quit(0 if failures==0 else 1)
