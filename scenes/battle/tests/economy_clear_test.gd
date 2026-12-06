extends SceneTree
## 使用真实Fee、BuildEconomyBridge、CombatFactsBridge；不发测试补贴、不放fixture、不免费补塔。
const PLANS := [
	[["C",360,-90],["A",-90,0],["C",360,90],["A",120,-90],["A",120,90],["A",-60,0]],
	[["A",0,-210],["C",150,90],["A",360,-210],["C",-30,60],["C",390,60],["C",150,-30]],
	[["C",-30,-30],["C",60,30],["C",-210,30],["C",210,-30],["C",-90,120],["C",120,150],["A",210,-90]],
	[["A",690,0],["C",540,150],["C",570,270],["C",510,390],["C",300,420],["C",150,240]],
]
var failures := 0
var reports: Array = []
func _initialize() -> void: call_deferred("run")
func run() -> void:
	# 禁止测试结果驱动正式UI场景；所有P2单例与接口照常运行。
	root.get_node("Flow").queue_free()
	await process_frame
	for lag in [2.0,6.0]:
		for station in range(4): await simulate(station,lag)
	for seed_value in [0,1,42]: await simulate(3,6.0,seed_value)
	var file := FileAccess.open("res://scenes/battle/tests/economy_clear_results.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(reports,"  "))
	print("ECONOMY_CLEAR failures=",failures)
	quit(1 if failures else 0)
func simulate(station: int, lag: float, seed_value: int = 4702) -> void:
	var path := "res://scenes/battle/battle_level_%d_art.tscn" % (station+1) if station<3 else "res://scenes/battle/battle_level_4.tscn"
	var b: Node2D = load(path).instantiate()
	b.use_defenses = false
	b.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(b)
	current_scene = b
	for base in b.director.bases: base.configure_points(3)
	var state := root.get_node("GameState")
	var fee := root.get_node("Fee")
	root.get_node("Settlement").start_run(&"tower_focus")
	state.begin_station(station,b.director.bases.size()*3)
	fee._income_timer.stop() # 模拟时钟代替真实时间，产费回调和次数上限不变。
	var economy: RefCounted = load("res://scripts/economy/build_economy_bridge.gd").attach(b.build)
	var facts: RefCounted = load("res://scripts/economy/combat_facts_bridge.gd").attach(b.events)
	var plan: Array = PLANS[station].duplicate(true)
	var income_time := 0.0
	var next_action := lag
	var build_log: Array = []
	var min_fee := int(state.fee)
	var t := 0.0
	if station==3: b.director.random_seed = seed_value
	b.director.start()
	while t<600 and not b.director.finished:
		t += 1.0/30
		income_time += 1.0/30
		if income_time>=float(fee._passive_interval):
			income_time -= float(fee._passive_interval)
			fee._on_income_tick()
		if t>=next_action:
			next_action += lag
			for spec in plan:
				var point := Vector2(spec[1],spec[2])
				if b.build.placement_reason(point,TowerData.make(spec[0]))!=&"": continue
				if state.fee < fee.get_tower_cost(StringName(spec[0])): break
				var tower: BattleTower = b.build.try_build(point,TowerData.make(spec[0]))
				if tower!=null: build_log.append({"time":snappedf(t,0.1),"kind":spec[0],"at":[point.x,point.y],"fee":state.fee})
				break # 每次操作只建一座，模拟人工反应。
		for tower in b.build.live_towers(): tower._physics_process(1.0/30)
		for enemy in b.director.live_enemies().duplicate():
			if not b.director.finished: enemy._physics_process(1.0/30)
		b.director._physics_process(1.0/30)
		min_fee = mini(min_fee,state.fee)
		if int(t*30)%150==0: await process_frame
	var won: bool = b.director.finished and b.director.live_enemies().is_empty() and b.director.bases.any(func(base): return base.health>0)
	var report := {"station":station+1,"seed":seed_value,"reaction_seconds":lag,"won":won,"seconds":snappedf(t,0.1),"kills":b.director.killed,"leaks":b.director.leaked,"base_points":b.director.bases.map(func(base): return base.health),"fee_remaining":state.fee,"min_fee":min_fee,"builds":build_log,"passive_ticks":fee._passive_ticks,"bridge_alive":economy!=null and facts!=null}
	reports.append(report)
	print("ECONOMY_RESULT ",JSON.stringify(report))
	if not won or min_fee<0 or fee._passive_ticks>20: failures+=1
	b.queue_free()
	await process_frame
