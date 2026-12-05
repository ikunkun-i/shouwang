extends SceneTree
var failures := 0
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
func run() -> void:
	for number in range(1,5):
		var path := "res://scenes/battle/battle_level_%d_art.tscn" % number if number<4 else "res://scenes/battle/battle_level_4.tscn"
		var b: Node2D = load(path).instantiate()
		b.process_mode = Node.PROCESS_MODE_DISABLED
		root.add_child(b)
		for point: Vector2 in b.track.slots:
			check(b.view.unproject(b.view.project(point)).distance_to(point)<0.001,"四关塔位点击投影往返")
			if not b.view.road.has(point):
				check(b.view.pick_point(b.view.project(point,12)).distance_to(point)<0.01,"可见高台顶面点击准确")
			if number==4:
				check(not b.track.road_cells().has(point),"第四关塔位不得占用道路")
				check(b.track.choose_facing(point)!=Vector2.ZERO,"道路外塔位仍可合法择向")
		if number==4:
			for spec in b.track.fixture_specs(): check(not b.track.road_cells().has(spec.point),"测试预放也不得堵路")
			for point in b.track.slots.duplicate(): b.build.place_fixture(point,TowerData.make("A"))
			# 不执行攻击，只检查满塔位时的物理沿路通行，避免用Boss穿透能力掩盖堵路。
			for kind in ["A","B","C"]:
				var enemy: BattleEnemy = b.director.spawn_enemy(kind,0)
				enemy.move_along_route(b.track.route_length(0)-1)
				check(not enemy.blocked and enemy.progress>=b.track.route_length(0)-1,"普通/远程/隐身都可走完道路")
				enemy.queue_free()
		b.queue_free()
		await process_frame
	print("LATEST_ART_TEST checks=%d failures=%d" % [checks,failures])
	quit(0 if failures==0 else 1)
