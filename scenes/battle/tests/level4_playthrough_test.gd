extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func run() -> void:
	for defend in [false,true]:
		var b := (load("res://scenes/battle/battle_level_4.tscn") as PackedScene).instantiate()
		b.use_defenses = defend
		b.process_mode = Node.PROCESS_MODE_DISABLED
		root.add_child(b)
		b.start()
		var replenished := 0
		for frame in range(60*900):
			if b.director.finished: break
			# 合法补放模拟玩家操作；仅用于战斗可达性，不代表经济平衡。
			if defend and frame%120==0 and is_instance_valid(b.director.boss) and not b.director.boss.dead:
				for point in b.track.slots:
					if b.build.place_fixture(point,TowerData.make("C"))!=null: replenished+=1
			for t: BattleTower in b.build.live_towers(): t._physics_process(1.0/60)
			for e: BattleEnemy in b.director.live_enemies():
				if b.director.finished: break
				e._physics_process(1.0/60)
			b.director._physics_process(1.0/60)
			if frame%120==0: await process_frame
		var expected := "胜利" if defend else "失败"
		if b.outcome!=expected:
			failures+=1
			push_error("Expected "+expected+" got "+b.outcome)
		print("REMAINING ", b.director.live_enemies().map(func(e: BattleEnemy): return [e.data.kind,e.health,e.progress]))
		print("LEVEL4_PLAY defend=%s result=%s time=%.1f replenished=%d" % [defend,b.outcome,b.director.elapsed,replenished])
		b.queue_free()
		await process_frame
	print("LEVEL4_PLAYTHROUGH failures=%d" % failures)
	quit(0 if failures==0 else 1)
