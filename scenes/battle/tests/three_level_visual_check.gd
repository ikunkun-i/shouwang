extends SceneTree
## 实际 GL 渲染与点击坐标验收，不改路线与战斗状态机。
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	for number in [2, 3]:
		var battle: Node2D = load("res://scenes/battle/battle_level_%d_art.tscn" % number).instantiate()
		battle.use_defenses = false
		root.add_child(battle)
		current_scene = battle
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/shouwang-level%d-art.png" % number)
		battle.placement_mode = true
		var point: Vector2 = battle.track.fixture_specs()[0].point
		Input.warp_mouse(battle.battlefield.to_global(point))
		await process_frame
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		battle._unhandled_input(click)
		if battle.build.towers.size() != 1:
			failures += 1
		else:
			if battle.build.live_towers()[0].position != point:
				failures += 1
		battle._unhandled_input(click)
		if battle.build.towers.size() != 1 or battle.build.placement_result.reason != &"occupied":
			failures += 1
		battle.queue_free()
		await process_frame
	var preview: Node2D = load("res://scenes/battle/tests/content_preview.tscn").instantiate()
	root.add_child(preview)
	for number in [1, 2, 3]:
		var key := InputEventKey.new()
		key.pressed = true
		key.keycode = KEY_F1 + number - 1
		preview._input(key)
		key.keycode = KEY_F
		preview._input(key)
		await process_frame
		var battle: Node2D = preview.battle
		battle.placement_mode = true
		key.keycode = KEY_3
		preview._input(key)
		Input.warp_mouse(battle.battlefield.to_global(battle.track.fixture_specs()[0].point))
		await process_frame
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		preview._input(click)
		if battle.build.live_towers().size() != 1 or battle.build.live_towers()[0].data.kind != "C":
			failures += 1
		if battle.director.bases[0].health != 3: failures += 1
	preview.queue_free()
	await process_frame
	print("THREE_LEVEL_VISUAL failures=%d" % failures)
	quit(0 if failures == 0 else 1)
