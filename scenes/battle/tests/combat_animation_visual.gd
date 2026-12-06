extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	for level in range(1,5):
		var path := "res://scenes/battle/battle_level_%d_art.tscn" % level if level<4 else "res://scenes/battle/battle_level_4.tscn"
		var battle: Node2D = load(path).instantiate()
		battle.process_mode = Node.PROCESS_MODE_DISABLED
		root.add_child(battle)
		current_scene = battle
		battle.director.start()
		var types := ["A","B","C"] if level<3 else ["A","B","C","N"]
		for i in range(types.size()):
			var enemy: BattleEnemy = battle.director.spawn_enemy(types[i],0)
			enemy.progress = 70+i*80
			enemy.position = battle.track.sample(0,enemy.progress)
			enemy.art_moving = true
			enemy.art_distance = i*9
		battle.status = "完整关卡美术动作版 / 敌人及防御塔实装预览"
		battle.view.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/shouwang-animation-level%d.png" % level)
		if level==4:
			var victim: BattleEnemy = battle.director.live_enemies().back()
			victim.take_damage(100000,true)
			battle.build.live_towers()[0].take_damage(100000,true)
			await process_frame
			for ghost in get_nodes_in_group("combat_remains"): ghost.age = 0.4
			battle.view.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/shouwang-animation-death.png")
		battle.queue_free()
		await process_frame
	quit()
