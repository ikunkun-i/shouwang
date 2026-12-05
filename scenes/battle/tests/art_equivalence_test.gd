extends SceneTree
## 比较相同输入下白模版和美术版的全部事实，防止换皮改变战斗逻辑。
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func verify(ok: bool, label: String) -> void:
	if not ok:
		failures+=1
		push_error(label)
func run() -> void:
	for pair in [["res://scenes/battle/battle.tscn", "res://scenes/battle/battle_level_1_art.tscn"], ["res://scenes/battle/battle_level_2.tscn", "res://scenes/battle/battle_level_2_art.tscn"], ["res://scenes/battle/battle_level_3.tscn", "res://scenes/battle/battle_level_3_art.tscn"]]:
		await compare_pair(pair)
	print("ART_EQUIVALENCE failures=%d" % failures)
	quit(0 if failures==0 else 1)

func compare_pair(pair: Array) -> void:
	for defenses in [true,false]:
		var battles: Array[Node2D] = []
		for path in pair:
			var battle: Node2D = load(path).instantiate()
			battle.use_defenses = defenses
			battle.process_mode = Node.PROCESS_MODE_DISABLED
			root.add_child(battle)
			battles.append(battle)
		var original := battles[0]
		var art := battles[1]
		verify(original.track.routes==art.track.routes,"路径必须完全一致")
		verify(original.track.slots==art.track.slots,"塔位顺序和坐标必须完全一致")
		verify(original.battlefield.transform==art.battlefield.transform,"显示变换保持一致")
		for slot: Vector2 in art.track.slots:
			verify(original.build.placement_reason(slot,TowerData.make("B"))==art.build.placement_reason(slot,TowerData.make("B")),"建造合法性一致")
		for battle in battles: battle.director.start()
		var steps := 0
		while not original.director.finished and steps<36000:
			for battle in battles:
				for tower in battle.build.live_towers().duplicate(): tower._physics_process(1.0/60.0)
				for enemy in battle.director.live_enemies().duplicate():
					if not battle.director.finished: enemy._physics_process(1.0/60.0)
				battle.director._physics_process(1.0/60.0)
			steps+=1
			if steps%60==0: await process_frame
		verify(original.result==("胜利" if defenses else "失败"),"原版正常结束")
		verify(original.result==art.result,"美术版终局一致")
		verify(original.events.history==art.events.history,"所有战斗事实及顺序完全一致")
		verify(original.director.killed==art.director.killed and original.director.leaked==art.director.leaked,"击杀漏怪一致")
		print("ART_EQUIVALENCE defenses=%s result=%s steps=%d facts=%d" % [defenses,art.result,steps,art.events.history.size()])
		for battle in battles: battle.queue_free()
		await process_frame
