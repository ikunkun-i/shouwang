extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var battle: Node2D = load("res://scenes/battle/battle_level_4.tscn").instantiate()
	battle.use_defenses = false
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(battle)
	current_scene = battle
	battle.director.start()
	var i := 0
	for kind in ["A","B","C","N"]:
		var enemy: BattleEnemy = battle.director.spawn_enemy(kind,0)
		enemy.progress = 350+i*110
		enemy.position = battle.track.sample(0,enemy.progress)
		i += 1
	battle.director.boss.progress = 90
	battle.director.boss.position = battle.track.sample(0,90)
	battle.status = "敌人位置标记预览 / N· 可瞬移一次，N− 已使用 / 非最终角色素材"
	battle.view.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-enemy-markers.png")
	quit()
