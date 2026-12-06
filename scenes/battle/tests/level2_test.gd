extends SceneTree
## 第二关：检查入口分支、中心上下进攻、剩余路程、落基地映射及完整波次。
const LEVEL := "res://scenes/battle/battle_level_2.tscn"
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("LEVEL2 FAIL: " + label)

func make_battle(defenses: bool) -> Node2D:
	var battle: Node2D = load(LEVEL).instantiate()
	battle.use_defenses = defenses
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(battle)
	return battle

func run() -> void:
	var layout := make_battle(false)
	var track: BattleTrack = layout.track
	check(layout.level_label == "I-1-2", "第二关标题")
	check(layout.director.waves.size() == 4, "独立四波资源")
	check(track.routes.size() == 3, "三个目标航路")
	var spawns: Array[Vector2] = []
	for points in track.all_route_points():
		if not spawns.has(points[0]): spawns.append(points[0])
		for i in range(1,points.size()):
			var step: Vector2 = points[i]-points[i-1]
			check(step.length()>0 and (is_zero_approx(step.x) or is_zero_approx(step.y)), "路径有向且无零长/斜线")
	check(spawns.size()==2 and spawns.has(Vector2(0,150)) and spawns.has(Vector2(360,150)), "只在两个旗帜生成敌人")
	for variant: StringName in [&"", &"lower_right", &"upper_left", &"upper_right"]:
		var points := track.route_points(2,variant)
		check(points[-1]==layout.director.bases[2].position, "中央分支终点正确："+variant)
		var enemy: BattleEnemy = layout.director.spawn_enemy("C",2,variant)
		var expected_length := track.route_length(2,variant)
		check(is_equal_approx(enemy.remaining_distance(),expected_length), "不同分支剩余路程正确："+variant)
		var before1: int = layout.director.bases[0].health
		var before2: int = layout.director.bases[1].health
		enemy.move_along_route(expected_length + 100)
		check(enemy.dead and layout.director.bases[0].health==before1 and layout.director.bases[1].health==before2, "跨多个拐角只扣中央基地："+variant)
	check(layout.director.bases[2].health==0 and layout.result=="", "四次中央漏怪仅中央失守，左右存活时继续战斗")
	layout.queue_free()
	await process_frame

	# 第一关使用同一个装配器，下面验证第二关R/F不会偷偷重置回第一关。
	var input_scene := make_battle(true)
	current_scene = input_scene
	input_scene.restart(false)
	await process_frame
	input_scene = current_scene
	check(input_scene.scene_file_path==LEVEL and input_scene.level_label=="I-1-2" and input_scene.build.towers.is_empty(), "F模式重置仍留在第二关")
	input_scene.process_mode = Node.PROCESS_MODE_DISABLED
	input_scene.restart(true)
	await process_frame
	input_scene = current_scene
	input_scene.process_mode = Node.PROCESS_MODE_DISABLED
	check(input_scene.scene_file_path==LEVEL and input_scene.build.towers.size()==12 and input_scene.director.waves.size()==4, "R模式恢复第二关12座预放塔及4波")
	input_scene.queue_free()
	await process_frame

	for defenses in [true,false]:
		var battle := make_battle(defenses)
		var director: WaveDirector = battle.director
		var build: BuildSystem = battle.build
		director.start()
		var elapsed := 0.0
		var observed_variants: Array[StringName] = []
		while not director.finished and elapsed<420.0:
			for tower in build.live_towers().duplicate(): tower._physics_process(1.0/60.0)
			for enemy in director.live_enemies().duplicate():
				if enemy.route_id==2 and not observed_variants.has(enemy.route_variant):
					observed_variants.append(enemy.route_variant)
				if not director.finished: enemy._physics_process(1.0/60.0)
			director._physics_process(1.0/60.0)
			elapsed+=1.0/60.0
			if int(elapsed*60)%60==0: await process_frame
		if not director.finished:
			for enemy in director.live_enemies(): print("STALLED ",enemy.data.kind," at=",enemy.position," target=",enemy.target.position if is_instance_valid(enemy.target) else Vector2.INF)
		check(battle.result==("胜利" if defenses else "失败"), "四波有防御胜利/无防御失败")
		if defenses:
			check(observed_variants.size()==4, "真实波次覆盖中央左右来源和上下进攻")
			check(director.killed+director.leaked==27, "27名敌人全部已结算，无卡死或丢失")
		var end_count := 0
		for fact: Dictionary in battle.events.history:
			if fact.event in [&"station_cleared",&"station_failed"]: end_count+=1
		check(end_count==1, "终局事实仅一次")
		print("P1_LEVEL2_SCENARIO defenses=%s result=%s seconds=%.2f killed=%d leaked=%d" % [defenses,battle.result,elapsed,director.killed,director.leaked])
		battle.queue_free()
		await process_frame
	print("P1_LEVEL2_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures==0 else 1)
