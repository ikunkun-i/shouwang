extends SceneTree
## 第三关拓扑、跨拐角漏怪、占用复用、重置和四波终局回归。
const LEVEL := "res://scenes/battle/battle_level_3.tscn"
var checks := 0
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("LEVEL3 FAIL: " + label)
func make_battle(defenses: bool) -> Node2D:
	var battle: Node2D = load(LEVEL).instantiate()
	battle.use_defenses = defenses
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(battle)
	return battle
func run() -> void:
	var layout := make_battle(false)
	var track: BattleTrack = layout.track
	check(track.routes.size()==3 and track.all_route_points().size()==6, "三条目标航路及六条连续分支")
	var spawns: Array[Vector2] = []
	for points in track.all_route_points():
		if not spawns.has(points[0]): spawns.append(points[0])
		for i in range(1,points.size()):
			var step: Vector2 = points[i]-points[i-1]
			check(step.length()>0 and (is_zero_approx(step.x) or is_zero_approx(step.y)), "道路连续正交")
	check(spawns.size()==3, "只有三个旗帜出怪口")
	for route in range(3):
		for variant in [StringName(""), StringName(["lower","outer","right"][route])]:
			var enemy: BattleEnemy = layout.director.spawn_enemy("C",route,variant)
			check(track.route_points(route,variant)[-1]==layout.director.bases[route].position, "分支终点对应基地")
			check(is_equal_approx(enemy.remaining_distance(),track.route_length(route,variant)), "剩余距离累计所有拐角")
			var health: Array[int] = []
			for base in layout.director.bases: health.append(base.health)
			enemy.move_along_route(track.route_length(route,variant)+100)
			for i in range(3):
				check(layout.director.bases[i].health==health[i]-(layout.director.bases[i].leak_damage if i==route else 0), "只扣目标基地")
	var point := Vector2(-150,0)
	var tower: BattleTower = layout.build.place_fixture(point, TowerData.make("A"))
	check(tower!=null, "合法塔位可放置")
	check(layout.build.place_fixture(point,TowerData.make("A"))==null, "占用不能重复放置")
	tower.take_damage(100000)
	check(track.is_available(track.nearest_slot(point)), "塔死亡立即释放")
	check(layout.build.place_fixture(point,TowerData.make("C"))!=null, "已释放塔位可复用")
	layout.queue_free()
	await process_frame
	var reset := make_battle(true)
	current_scene = reset
	reset.restart(false)
	await process_frame
	check(current_scene.scene_file_path==LEVEL and current_scene.build.towers.is_empty(), "F仍在第三关")
	current_scene.restart(true)
	await process_frame
	check(current_scene.scene_file_path==LEVEL and current_scene.build.towers.size()==18, "R恢复第三关预放塔")
	current_scene.queue_free()
	await process_frame
	for defenses in [true,false]:
		var battle := make_battle(defenses)
		var director: WaveDirector = battle.director
		director.start()
		var elapsed := 0.0
		var branches: Dictionary = {}
		while not director.finished and elapsed<600:
			for tower_unit in battle.build.live_towers().duplicate(): tower_unit._physics_process(1.0/60.0)
			for enemy in director.live_enemies().duplicate():
				branches[str(enemy.route_id)+":"+enemy.route_variant] = true
				if not director.finished: enemy._physics_process(1.0/60.0)
			director._physics_process(1.0/60.0)
			elapsed += 1.0/60.0
			if int(elapsed*60)%60==0: await process_frame
		if not director.finished:
			for enemy in director.live_enemies(): print("STALLED ",enemy.data.kind," at=",enemy.position," target=",enemy.target.position if is_instance_valid(enemy.target) else Vector2.INF)
		check(battle.result==("胜利" if defenses else "失败"), "有防御胜利/无防御失败")
		if defenses:
			check(director.killed+director.leaked==33, "33名敌人全部结算")
			check(branches.size()==6, "实际波次覆盖六个分支")
		var ends := 0
		for fact: Dictionary in battle.events.history:
			if fact.event in [&"station_cleared",&"station_failed"]: ends+=1
		check(ends==1, "终局只发一次")
		print("P1_LEVEL3_SCENARIO defenses=%s result=%s seconds=%.2f killed=%d leaked=%d" % [defenses,battle.result,elapsed,director.killed,director.leaked])
		battle.queue_free()
		await process_frame
	print("P1_LEVEL3_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures==0 else 1)
