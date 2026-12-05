extends SceneTree
var failures := 0
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
func make_battle(defenses: bool = true) -> Node2D:
	var scene := load("res://scenes/battle/battle_level_4.tscn") as PackedScene
	var b := scene.instantiate() as Node2D
	b.use_defenses = defenses
	b.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(b)
	return b
func count_fact(b: Node2D, kind: StringName) -> int:
	var count := 0
	for fact in b.events.history:
		if fact.event==kind: count+=1
	return count
func run() -> void:
	var content := LevelContent.get_level(3,true)
	check(content.encounter_type=="boss" and content.base_positions.size()==1,"Level4独立契约/一个基地")
	var b := make_battle()
	check(b.track.routes.size()==1 and b.track.routes[0][-1]==b.base.position,"连续路径到唯一基地")
	for p: Vector2 in b.track.road_cells():
		check(b.view.unproject(b.view.project(p)).distance_to(p)<0.001,"投影往返不改变格心")
	b.start()
	var boss: PirateBoss = b.director.boss
	boss.entrance_sweep()
	boss.entrance_sweep()
	for t: BattleTower in b.build.live_towers(): check(is_equal_approx(t.health,t.data.max_health*0.75),"登场25%最大生命且仅一次")
	var old_pos := boss.position
	boss._physics_process(1.0/60)
	check(boss.position!=old_pos,"有塔仍然移动")
	var before: int = b.director.live_enemies().size()
	boss.progress = 300
	boss.position = b.track.sample(0,300)
	boss.summon_reinforcements()
	check(b.director.live_enemies().size()-before in [3,4],"召唤3到4只")
	for e: BattleEnemy in b.director.live_enemies():
		if e!=boss: check(e.progress<=boss.progress-60,"召唤物沿同一航路位于Boss后方")
	boss.take_damage(boss.data.max_health*0.6)
	check(boss.phase==2 and boss.overclock_left>0 and not boss.accepts_negative_effects(),"40%超频/二阶段/负面免疫接口")
	var hp := boss.health
	boss.enter_second_phase()
	check(boss.health==hp,"回血仅一次")
	boss.overclock_left = 0
	check(boss.accepts_negative_effects(),"免疫到期")
	var locked: Array[Vector2] = b.track.blocked_cells.duplicate()
	check(locked.size() in [3,4],"封锁3到4个空塔位")
	for p in locked:
		check(b.build.placement_reason(p,TowerData.make("A"))==&"blocked","封锁阻止建造")
	for t: BattleTower in b.build.live_towers(): check(not locked.has(t.position),"封锁不影响已建塔")
	var victim: BattleTower = b.build.live_towers()[0]
	boss.position = victim.position+Vector2(45,45)
	hp = victim.health
	boss.crush()
	check(is_equal_approx(victim.health,hp-victim.data.max_health*0.25),"碾压包含3x3方形角点")
	boss.position = victim.position+Vector2(45.1,45)
	hp = victim.health
	boss.crush()
	check(victim.health==hp,"碾压不包含范围外")
	boss.position = victim.position
	hp = victim.health
	boss.gun_tick_damage()
	check(victim.health<hp and boss.gun_targets.size()<=3,"机枪持续伤害至多3目标")
	for t in boss.gun_targets.duplicate(): t.take_damage(t.health)
	await process_frame
	boss.gun_tick_damage()
	check(boss.gun_targets.size()<=3,"机枪目标释放后安全补选")
	var pool: Array[BattleTower] = b.build.live_towers()
	victim = pool[0]
	boss.position = victim.position
	boss.tuning = boss.tuning.duplicate()
	boss.tuning.destroy_radius = 0.1
	hp = victim.health
	boss.demolish()
	check(victim.dead or victim.health<hp,"摧毁附近随机一塔")
	boss.take_damage(boss.health+1)
	b.director._physics_process(0.1)
	check(not b.director.finished,"Boss死亡仍等待召唤物")
	for e: BattleEnemy in b.director.live_enemies().duplicate(): e.take_damage(e.health+1,true)
	b.director._physics_process(0.1)
	b.director._physics_process(0.1)
	check(b.director.finished and b.outcome=="胜利" and count_fact(b,&"station_cleared")==1,"清空全部敌人胜利仅一次")
	b.queue_free()
	await process_frame
	b = make_battle(false)
	b.start()
	boss = b.director.boss
	b.base.receive_leak()
	boss.progress = b.track.route_length(0)-1
	boss.position = b.track.sample(0,boss.progress)
	boss.move_along_route(2)
	b.base.destroy_remaining_points()
	check(b.outcome=="失败" and count_fact(b,&"base_destroyed")==1 and count_fact(b,&"station_failed")==1,"Boss抵达直接摧毁且仅一次")
	for fact in b.events.history:
		if fact.event==&"base_destroyed": check(fact.facts.points_lost==2,"只报剩余基地点数")
	b.queue_free()
	await process_frame
	# 从空地图模拟屏幕点击，检查投影逆变换与重复占用。
	b = make_battle(false)
	var point: Vector2 = b.track.fixture_specs()[0].point
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = b.view.project(point)
	b._unhandled_input(click)
	b._unhandled_input(click)
	check(b.build.live_towers().size()==1 and b.build.live_towers()[0].position==point,"投影点击落点准确且不能重复占用")
	click.button_index = MOUSE_BUTTON_RIGHT
	b._unhandled_input(click)
	check(b.build.live_towers().is_empty(),"右键只移除测试塔并释放塔位")
	check(count_fact(b,&"tower_sold")==0,"测试移除不伪造退款事实")
	b.queue_free()
	await process_frame
	print("LEVEL4_TEST checks=%d failures=%d" % [checks,failures])
	quit(0 if failures==0 else 1)
